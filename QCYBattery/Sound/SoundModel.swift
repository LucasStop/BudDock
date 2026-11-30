import Foundation
import Observation

/// Modelo do som do sistema (saídas de áudio, saída padrão, volume e mudo).
/// Inerte até `start()` ser chamado; toda mudança vinda do sistema só atualiza estado local sem reescrever.
@MainActor
@Observable
final class SoundModel {
    private(set) var outputs: [AudioOutput] = []
    private(set) var defaultOutputID: UInt32?
    private(set) var volume: Float = 0
    private(set) var isMuted = false
    private(set) var canSetVolume = false

    @ObservationIgnored private let controller: any AudioOutputControlling
    @ObservationIgnored private var isStarted = false

    init(controller: any AudioOutputControlling = SystemAudioOutputs()) {
        self.controller = controller
    }

    deinit {
        controller.stopObserving()
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        controller.startObserving { [weak self] in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        refresh()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        controller.stopObserving()
    }

    func setVolume(_ rawVolume: Float) {
        guard isStarted, canSetVolume, let id = defaultOutputID, !rawVolume.isNaN else { return }
        let clamped = min(max(rawVolume, 0), 1)
        volume = clamped
        do {
            try controller.setVolume(clamped, of: id)
        } catch {
            refresh()
        }
    }

    func toggleMute() {
        guard isStarted, let id = defaultOutputID else { return }
        let nextMuted = !isMuted
        isMuted = nextMuted
        do {
            try controller.setMuted(nextMuted, of: id)
        } catch {
            refresh()
        }
    }

    func select(_ output: AudioOutput) {
        guard isStarted, output.id != defaultOutputID else { return }
        do {
            try controller.setDefaultOutput(output.id)
        } catch {
            refresh()
        }
    }

    private func refresh() {
        guard isStarted else { return }
        let currentOutputs = controller.outputs()
        let currentDefaultID = controller.defaultOutputID()

        if outputs != currentOutputs { outputs = currentOutputs }
        if defaultOutputID != currentDefaultID { defaultOutputID = currentDefaultID }

        guard let id = currentDefaultID else {
            if volume != 0 { volume = 0 }
            if isMuted { isMuted = false }
            if canSetVolume { canSetVolume = false }
            return
        }

        let currentOutput = currentOutputs.first { $0.id == id }
        let currentVolume = controller.volume(of: id)
        let nextCanSetVolume = (currentOutput?.canSetVolume ?? false) && currentVolume != nil
        let nextVolume = currentVolume.map { min(max($0, 0), 1) } ?? 0
        let nextMuted = controller.isMuted(id) ?? false

        if canSetVolume != nextCanSetVolume { canSetVolume = nextCanSetVolume }
        if volume != nextVolume { volume = nextVolume }
        if isMuted != nextMuted { isMuted = nextMuted }
    }
}
