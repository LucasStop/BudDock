#if DEBUG
import AppKit
import Foundation
import QCYKit

/// Link de mentira só para o canvas do Xcode: não fala com o fone, devolve o estado que o preview injeta.
final class PreviewQCYLink: QCYLink, @unchecked Sendable {
    var onState: (@Sendable (QCYState) -> Void)?
    var onAdvertisement: (@Sendable (QCYAdvertisement) -> Void)?
    var onReady: (@Sendable () -> Void)?
    var onDisconnect: (@Sendable () -> Void)?
    func start() {}
    func stop() {}
    func refresh() {}
    func refreshKeyMap() {}
    func send(_ packet: QCYPacket) {}
    func setKeyFunction(_ function: QCYKeyFunction, for gesture: QCYGesture) {}
}

@MainActor
private final class PreviewActivationPolicyApplier: ActivationPolicyApplying {
    func apply(_ policy: NSApplication.ActivationPolicy) {}
}

@MainActor
private final class PreviewLaunchAtLoginController: LaunchAtLoginControlling {
    var isEnabled: Bool
    init(isEnabled: Bool) { self.isEnabled = isEnabled }
    func setEnabled(_ enabled: Bool) throws { isEnabled = enabled }
}

private struct PreviewMacroEffects: MacroEffects, Sendable {
    func postKey(_ shortcut: MacroKeyShortcut) async throws {}
    func open(_ target: MacroOpenTarget) async throws {}
    func runProcess(
        executableURL: URL,
        arguments: [String],
        timeout: Duration
    ) async throws -> MacroProcessOutput {
        MacroProcessOutput(exitCode: 0, wasTruncated: false)
    }
}

@MainActor
func previewMacroStore(macros: [Macro] = []) -> MacroStore {
    MacroStore.inMemory(macros: macros)
}

func previewMacroRunner() -> MacroRunner {
    MacroRunner(effects: PreviewMacroEffects())
}

enum PreviewScenario { case connected, charging, loading, disconnected }

@MainActor
func previewModel(
    _ scenario: PreviewScenario,
    readOnly: Bool = false,
    macroStore: MacroStore = .inMemory()
) -> QCYViewModel {
    let link = PreviewQCYLink()
    let model = QCYViewModel(link: link, isReadOnly: readOnly, macroStore: macroStore)
    switch scenario {
    case .connected:
        var state = QCYState()
        state.left = QCYBatteryLevel(raw: 90)
        state.right = QCYBatteryLevel(raw: 91)
        state.ancScene = QCYANScene(mode: 0x03, subScene: 0x02, noiseValue: 0x00)
        state.isLDACEnabled = true
        state.isLowLatencyEnabled = false
        state.soundEffect = .spatial
        state.balance = 42
        state.powerOff = .fifteenMinutes
        state.toneVolume = .medium
        state.wearDetection = QCYWearDetection(
            isEnabled: true,
            musicControl: .pauseAndResume,
            isANCSwitchEnabled: false
        )
        state.keyMap = [
            .leftSingleTap: .unassigned,
            .rightSingleTap: .playPause,
            .leftDoubleTap: .previousTrack,
            .rightDoubleTap: .nextTrack,
            .leftTripleTap: .ancMode,
            .rightTripleTap: .voiceAssistant
        ]
        link.onState?(state)
    case .charging:
        var state = QCYState()
        state.left = QCYBatteryLevel(raw: 0x80 | 84)
        state.right = QCYBatteryLevel(raw: 0x80 | 86)
        state.ancScene = QCYANScene(mode: 0x02, subScene: 0x00, noiseValue: 0x00)
        state.soundEffect = .default
        state.balance = 50
        state.powerOff = .disabled
        state.toneVolume = .lower
        link.onState?(state)
    case .loading:
        break
    case .disconnected:
        link.onDisconnect?()
    }
    return model
}

@MainActor
func previewPreferences(
    showInMenuBar: Bool = true,
    showInDock: Bool = true,
    launchAtLogin: Bool = true,
    lowBatteryAlertEnabled: Bool = true,
    criticalBatteryAlertEnabled: Bool = true,
    globalANCHotKey: MacroKeyShortcut? = nil,
    callRuleEnabled: Bool = true,
    callRuleScene: QCYANCChoice = .transparency
) -> PreferencesModel {
    let suiteName = "com.lucasstop.BudDock.preview.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    defaults.set(showInMenuBar, forKey: "preferences.showInMenuBar")
    defaults.set(showInDock, forKey: "preferences.showInDock")
    defaults.set(lowBatteryAlertEnabled, forKey: "preferences.lowBatteryAlert")
    defaults.set(criticalBatteryAlertEnabled, forKey: "preferences.criticalBatteryAlert")
    defaults.set(callRuleEnabled, forKey: "preferences.contextRule.call.enabled")
    defaults.set(callRuleScene.rawValue, forKey: "preferences.contextRule.call.scene")
    if let globalANCHotKey, let data = try? JSONEncoder().encode(globalANCHotKey) {
        defaults.set(data, forKey: "preferences.globalANCHotKey")
    }
    return PreferencesModel(
        defaults: defaults,
        policyApplier: PreviewActivationPolicyApplier(),
        loginController: PreviewLaunchAtLoginController(isEnabled: launchAtLogin),
        notifier: NoOpBatteryNotifier()
    )
}

@MainActor
func previewContextCoordinator(
    model: QCYViewModel,
    preferences: PreferencesModel,
    isRecordingHotKey: Bool = false
) -> ContextRuleCoordinator {
    let coordinator = ContextRuleCoordinator(
        model: model,
        preferences: preferences,
        hotKeyRegistrar: NoOpGlobalHotKeyRegistrar(),
        callMonitor: NoOpCallActivityMonitor()
    )
    coordinator.isRecordingHotKey = isRecordingHotKey
    return coordinator
}

@MainActor
func previewWindow(
    _ scenario: PreviewScenario = .connected,
    readOnly: Bool = false,
    tab: QCYTab = .status
) -> QCYView {
    let model = previewModel(scenario, readOnly: readOnly)
    let preferences = previewPreferences()
    return QCYView(
        model: model,
        preferences: preferences,
        contextCoordinator: previewContextCoordinator(model: model, preferences: preferences),
        selectedTab: tab
    )
}

private final class PreviewAudioOutputs: AudioOutputControlling, @unchecked Sendable {
    var availableOutputs: [AudioOutput]
    var currentDefaultID: UInt32?
    var volumes: [UInt32: Float]
    var mutes: [UInt32: Bool]
    private var onChange: (@Sendable () -> Void)?

    init(
        outputs: [AudioOutput],
        defaultID: UInt32?,
        volumes: [UInt32: Float],
        mutes: [UInt32: Bool]
    ) {
        self.availableOutputs = outputs
        self.currentDefaultID = defaultID
        self.volumes = volumes
        self.mutes = mutes
    }

    func outputs() -> [AudioOutput] { availableOutputs }
    func defaultOutputID() -> UInt32? { currentDefaultID }
    func setDefaultOutput(_ id: UInt32) throws {
        currentDefaultID = id
        onChange?()
    }
    func volume(of id: UInt32) -> Float? { volumes[id] }
    func setVolume(_ volume: Float, of id: UInt32) throws { volumes[id] = volume }
    func isMuted(_ id: UInt32) -> Bool? { mutes[id] }
    func setMuted(_ muted: Bool, of id: UInt32) throws { mutes[id] = muted }
    func startObserving(_ onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }
    func stopObserving() { onChange = nil }
}

@MainActor
func previewSoundModel(
    volume: Float = 0.72,
    isMuted: Bool = false,
    canSetVolume: Bool = true,
    includeEarbuds: Bool = false,
    longList: Bool = false
) -> SoundModel {
    var outputs: [AudioOutput] = [
        AudioOutput(id: 1, name: "MacBook Pro Speakers", transport: .builtIn, canSetVolume: true),
        AudioOutput(id: 2, name: "LG ULTRAWIDE", transport: .displayPort, canSetVolume: false),
        AudioOutput(id: 3, name: "Odyssey G30B", transport: .hdmi, canSetVolume: false),
        AudioOutput(id: 4, name: "TV Sala", transport: .airPlay, canSetVolume: true),
        AudioOutput(id: 5, name: "USB Audio DAC", transport: .usb, canSetVolume: true)
    ]
    if includeEarbuds || longList {
        outputs.insert(
            AudioOutput(id: 6, name: "QCY MeloBuds Pro", transport: .bluetooth, canSetVolume: true),
            at: 3
        )
    }
    if longList {
        outputs.append(contentsOf: [
            AudioOutput(id: 7, name: "AirPods Pro", transport: .bluetooth, canSetVolume: true),
            AudioOutput(id: 8, name: "HomePod", transport: .airPlay, canSetVolume: true),
            AudioOutput(id: 9, name: "Dell U2723QE", transport: .displayPort, canSetVolume: false)
        ])
    }
    let defaultID: UInt32 = !canSetVolume ? 2 : (includeEarbuds ? 6 : 1)
    let volumes: [UInt32: Float] = canSetVolume ? [defaultID: volume] : [:]
    let controller = PreviewAudioOutputs(
        outputs: outputs,
        defaultID: defaultID,
        volumes: volumes,
        mutes: [defaultID: isMuted]
    )
    let model = SoundModel(controller: controller)
    model.start()
    return model
}

private final class PreviewAppAudioSource: AppAudioSource, @unchecked Sendable {
    var apps: [AppAudioApp]
    private var onChange: (@Sendable () -> Void)?

    init(apps: [AppAudioApp]) {
        self.apps = apps
    }

    func activeApps() -> [AppAudioApp] { apps }
    func startObserving(_ onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }
    func stopObserving() { onChange = nil }
}

@MainActor
private final class PreviewAppAudioController: AppAudioControlling {
    var permission: AppAudioPermission

    init(permission: AppAudioPermission) {
        self.permission = permission
    }

    func apply(_ setting: AppAudioSetting, to app: AppAudioApp) {}
    func release(bundleID: String) {}
    func releaseAll() {}
    func cleanupOrphans() {}
}

enum AppAudioPreviewScenario {
    case playing
    case permissionDenied
    case empty
    case collapsed
}

@MainActor
func previewAppAudioModel(_ scenario: AppAudioPreviewScenario) -> AppAudioModel {
    let suiteName = "com.lucasstop.BudDock.preview.appAudio.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    let store = AppAudioStore(defaults: defaults)

    let sampleApps: [AppAudioApp] = [
        AppAudioApp(bundleID: "com.apple.Safari", name: "Safari", processObjectIDs: [101]),
        AppAudioApp(bundleID: "com.apple.Music", name: "Música", processObjectIDs: [102]),
        AppAudioApp(bundleID: "com.google.Chrome", name: "Chrome", processObjectIDs: [103]),
        AppAudioApp(bundleID: "com.spotify.client", name: "Spotify", processObjectIDs: [104]),
        AppAudioApp(bundleID: "com.apple.FaceTime", name: "FaceTime", processObjectIDs: [105]),
        AppAudioApp(bundleID: "us.zoom.xos", name: "Zoom", processObjectIDs: [106])
    ]

    let sourceApps: [AppAudioApp]
    let permission: AppAudioPermission
    switch scenario {
    case .playing:
        sourceApps = sampleApps
        permission = .granted
    case .permissionDenied:
        sourceApps = Array(sampleApps.prefix(2))
        permission = .denied
    case .empty:
        sourceApps = []
        permission = .granted
    case .collapsed:
        sourceApps = Array(sampleApps.prefix(3))
        permission = .granted
    }

    let model = AppAudioModel(
        source: PreviewAppAudioSource(apps: sourceApps),
        controller: PreviewAppAudioController(permission: permission),
        store: store,
        defaultIgnoredBundleIDs: ["com.apple.FaceTime", "us.zoom.xos"]
    )
    model.start()

    switch scenario {
    case .playing:
        model.setExpanded(true)
        model.setGain(0.55, for: "com.apple.Music")
        model.setGain(1.50, for: "com.google.Chrome")
        model.toggleMute(for: "com.spotify.client")
    case .permissionDenied, .empty:
        model.setExpanded(true)
    case .collapsed:
        model.setExpanded(false)
    }

    return model
}
#endif
