import Foundation
import Observation

/// Estado do ANC automático por ruído mostrado em Ajustes (T19).
enum AmbientStatus: Equatable, Sendable {
    case off
    case waiting
    case measuring(AmbientBand)
    case pausedByCall
    case denied
}

/// Coordena o atalho global de ANC, as regras de ANC por contexto (chamada em andamento e Foco) e o ANC automático
/// por ruído ambiente.
/// Permanece inerte quando não configurado: não registra atalho se `globalANCHotKey == nil` e não inicia o monitor
/// de áudio enquanto a regra de chamada estiver desligada.
@MainActor
@Observable
final class ContextRuleCoordinator {
    private(set) var activeFocusScene: QCYANCChoice?
    private(set) var isCallActive = false
    private(set) var hotKeyError: GlobalHotKeyError?
    var isRecordingHotKey = false
    private(set) var ambientStatus: AmbientStatus = .off
    private(set) var ambientLevel: Float?

    @ObservationIgnored private let model: QCYViewModel
    @ObservationIgnored private let preferences: PreferencesModel
    @ObservationIgnored private let hotKeyRegistrar: any GlobalHotKeyRegistering
    @ObservationIgnored private let callMonitor: any CallActivityMonitoring
    @ObservationIgnored private let ambientSampler: any AmbientNoiseSampling
    @ObservationIgnored private let ambientInterval: Duration
    @ObservationIgnored private let ambientSampleDuration: Duration
    @ObservationIgnored private let ambientSettleDelay: Duration
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var selector = AmbientSceneSelector()
    @ObservationIgnored private var ambientTask: Task<Void, Never>?
    @ObservationIgnored private var isSampling = false
    @ObservationIgnored private let runnerFactory: @MainActor (QCYViewModel) -> QCYIntentRunner
    @ObservationIgnored private var policy = ContextRulePolicy()
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var callApplyTask: Task<Void, Never>?

    init(
        model: QCYViewModel,
        preferences: PreferencesModel,
        hotKeyRegistrar: any GlobalHotKeyRegistering = CarbonGlobalHotKeyRegistrar(),
        callMonitor: any CallActivityMonitoring = CoreAudioCallActivityMonitor(),
        ambientSampler: any AmbientNoiseSampling = AVAudioEngineAmbientNoiseSampler(),
        ambientInterval: Duration = .seconds(5),
        ambientSampleDuration: Duration = .milliseconds(1500),
        ambientSettleDelay: Duration = .milliseconds(300),
        now: @escaping () -> Date = Date.init,
        runnerFactory: @escaping @MainActor (QCYViewModel) -> QCYIntentRunner = { QCYIntentRunner(model: $0) }
    ) {
        self.model = model
        self.preferences = preferences
        self.hotKeyRegistrar = hotKeyRegistrar
        self.callMonitor = callMonitor
        self.ambientSampler = ambientSampler
        self.ambientInterval = ambientInterval
        self.ambientSampleDuration = ambientSampleDuration
        self.ambientSettleDelay = ambientSettleDelay
        self.now = now
        self.runnerFactory = runnerFactory
    }

    static func inert(model: QCYViewModel, preferences: PreferencesModel) -> ContextRuleCoordinator {
        ContextRuleCoordinator(
            model: model,
            preferences: preferences,
            hotKeyRegistrar: NoOpGlobalHotKeyRegistrar(),
            callMonitor: NoOpCallActivityMonitor(),
            ambientSampler: NoOpAmbientNoiseSampler()
        )
    }

    // MARK: - Ciclo de vida

    func start() {
        guard !isStarted else { return }
        isStarted = true

        hotKeyRegistrar.onTrigger = { [weak self] in
            self?.handleHotKeyTriggered()
        }
        callMonitor.onChange = { [weak self] active in
            self?.handleCallActivityChanged(active)
        }

        if let shortcut = preferences.globalANCHotKey {
            registerStoredHotKey(shortcut)
        }

        if preferences.callRuleEnabled {
            callMonitor.start()
            if callMonitor.isActive {
                handleCallActivityChanged(true)
            }
        }

        if preferences.ambientNoise.enabled {
            startAmbient()
        }
    }

    func stop() {
        isStarted = false
        stopAmbient()
        callApplyTask?.cancel()
        callApplyTask = nil
        hotKeyRegistrar.onTrigger = nil
        hotKeyRegistrar.unregister()
        callMonitor.onChange = nil
        callMonitor.stop()
        isCallActive = false
    }

    // MARK: - Atalho global

    @discardableResult
    func updateGlobalHotKey(_ shortcut: MacroKeyShortcut?) -> Bool {
        hotKeyError = nil
        guard let shortcut else {
            hotKeyRegistrar.unregister()
            preferences.setGlobalANCHotKey(nil)
            return true
        }
        guard !shortcut.modifiers.isEmpty else {
            hotKeyError = .missingModifiers
            return false
        }

        do {
            try hotKeyRegistrar.register(shortcut)
            preferences.setGlobalANCHotKey(shortcut)
            return true
        } catch let error as GlobalHotKeyError {
            hotKeyError = error
            return false
        } catch {
            hotKeyError = .registrationFailed(-1)
            return false
        }
    }

    func clearHotKeyError() {
        hotKeyError = nil
    }

    func reportMissingModifiers() {
        hotKeyError = .missingModifiers
    }

    func handleHotKeyTriggered() {
        guard !isRecordingHotKey else { return }
        model.cycleANC()
    }

    // MARK: - Regras de contexto

    func setCallRuleEnabled(_ enabled: Bool) {
        preferences.setCallRuleEnabled(enabled)
        guard isStarted else { return }

        if enabled {
            callMonitor.start()
            if callMonitor.isActive {
                handleCallActivityChanged(true)
            }
        } else {
            if !preferences.ambientNoise.enabled { callMonitor.stop() }
            let wasActive = isCallActive || policy.isActive(.call)
            isCallActive = false
            if wasActive {
                scheduleCallTransition(active: false)
            }
        }
    }

    func setCallRuleScene(_ scene: QCYANCChoice) {
        preferences.setCallRuleScene(scene)
        guard isStarted, preferences.callRuleEnabled, policy.isActive(.call) else { return }
        scheduleCallTransition(active: true)
    }

    func handleCallActivityChanged(_ active: Bool) {
        // O próprio microfone do ANC automático liga o "dispositivo em uso": não é chamada.
        if isSampling { return }
        isCallActive = active
        if active && !preferences.callRuleEnabled {
            return
        }
        scheduleCallTransition(active: active)
    }

    /// Aplicado pelo `QCYFocusFilterIntent` quando um Foco com filtro do QCYBattery liga (`scene != nil`)
    /// ou desliga (`scene == nil`).
    func handleFocusFilter(_ scene: QCYANCChoice?) async {
        activeFocusScene = scene
        let runner = runnerFactory(model)
        if model.phase == .loading {
            try? await runner.waitForConnection()
        }

        let currentScene = model.ancSelection
        let target: QCYANCChoice?
        if let scene {
            target = policy.enterFocus(target: scene, currentScene: currentScene)
        } else {
            target = policy.exitFocus(currentScene: currentScene)
        }

        guard let target else { return }
        try? await runner.setNoiseMode(target)
    }

    // MARK: - Privado

    private func registerStoredHotKey(_ shortcut: MacroKeyShortcut) {
        do {
            try hotKeyRegistrar.register(shortcut)
            hotKeyError = nil
        } catch let error as GlobalHotKeyError {
            hotKeyError = error
        } catch {
            hotKeyError = .registrationFailed(-1)
        }
    }

    private func scheduleCallTransition(active: Bool) {
        callApplyTask?.cancel()
        callApplyTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.applyCallTransition(active: active)
        }
    }

    private func applyCallTransition(active: Bool) async {
        let runner = runnerFactory(model)
        if model.phase == .loading {
            try? await runner.waitForConnection()
        }
        guard !Task.isCancelled else { return }

        let currentScene = model.ancSelection
        let target: QCYANCChoice?
        if active {
            target = policy.enterCall(
                settings: preferences.contextRuleSettings,
                currentScene: currentScene
            )
        } else {
            target = policy.exitCall(currentScene: currentScene)
        }

        guard let target, model.phase == .connected else { return }
        try? await runner.setNoiseMode(target)
    }
}

// MARK: - ANC automático por ruído

extension ContextRuleCoordinator {
    func updateAmbient(_ settings: AmbientNoiseSettings) {
        let wasEnabled = preferences.ambientNoise.enabled
        preferences.setAmbientNoise(settings)
        selector.settings = settings
        guard isStarted else { return }
        if settings.enabled && !wasEnabled {
            startAmbient()
        } else if !settings.enabled && wasEnabled {
            stopAmbient()
        }
    }

    /// Uma leitura do microfone e, se a faixa mudou, a escrita no fone. Público ao módulo para testes.
    func ambientTick() async {
        let settings = preferences.ambientNoise
        guard settings.enabled else { return }
        // Só age com o ANC ligado: Normal ou Transparência escolhidos pelo usuário não são sobrescritos.
        guard model.phase == .connected, !model.isReadOnly, model.ancChoice == .anc else {
            ambientStatus = .waiting
            return
        }
        if settings.pauseDuringCalls && callMonitor.isActive {
            ambientStatus = .pausedByCall
            return
        }

        isSampling = true
        let level: Float
        do {
            level = try await ambientSampler.sampleLevel(duration: ambientSampleDuration)
        } catch let error as AmbientNoiseError {
            await finishSampling()
            ambientStatus = error == .denied ? .denied : .waiting
            return
        } catch {
            await finishSampling()
            return
        }
        await finishSampling()
        guard !Task.isCancelled, preferences.ambientNoise.enabled else { return }

        ambientLevel = level
        selector.settings = settings
        guard let band = selector.ingest(level: level, now: now()) else {
            ambientStatus = selector.band.map(AmbientStatus.measuring) ?? .waiting
            return
        }
        ambientStatus = .measuring(band)
        let target = settings.target(for: band)
        do {
            try await runnerFactory(model).setANCScene(target.subMode, level: target.level)
        } catch {
            selector.forget()
        }
    }

    fileprivate func startAmbient() {
        selector = AmbientSceneSelector(settings: preferences.ambientNoise)
        ambientStatus = .waiting
        if !preferences.callRuleEnabled { callMonitor.start() }
        ambientTask?.cancel()
        ambientTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.ambientTick()
                try? await Task.sleep(for: self.ambientInterval)
            }
        }
    }

    private func stopAmbient() {
        let wasRunning = ambientTask != nil
        ambientTask?.cancel()
        ambientTask = nil
        ambientStatus = .off
        ambientLevel = nil
        if wasRunning && !preferences.callRuleEnabled { callMonitor.stop() }
    }

    /// Espera o fim dos avisos do CoreAudio causados pela captura e re-sincroniza o estado de chamada real.
    private func finishSampling() async {
        try? await Task.sleep(for: ambientSettleDelay)
        isSampling = false
        if callMonitor.isActive != isCallActive {
            handleCallActivityChanged(callMonitor.isActive)
        }
    }
}
