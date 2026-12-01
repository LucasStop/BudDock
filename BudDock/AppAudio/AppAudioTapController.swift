import AppKit
import CoreAudio
import Foundation
import Observation

/// Aplica volume e mudo por app com process taps. Um tap por app; ajuste neutro destrói o tap.
/// Permissão: probe sem mudo na primeira ativação; nunca deixa o app mudo sem sinal confirmado.
@MainActor
@Observable
final class AppAudioTapController: AppAudioControlling {
    private struct Entry {
        var app: AppAudioApp
        var setting: AppAudioSetting
        let outputUID: String
        let token: UInt64
        var session: ProcessTapSession?
        /// Probe ou criação em curso; `nil` com `session` `nil` significa que a última tentativa não deu tap.
        var task: Task<Void, Never>?
    }

    private(set) var permission: AppAudioPermission = .unknown

    @ObservationIgnored private var entries: [String: Entry] = [:]
    @ObservationIgnored private var nextToken: UInt64 = 0
    @ObservationIgnored private var outputListener: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?
    @ObservationIgnored private let probeDuration: Duration

    init(probeDuration: Duration = .milliseconds(400)) {
        self.probeDuration = probeDuration
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseAll() }
        }
    }

    func apply(_ setting: AppAudioSetting, to app: AppAudioApp) {
        guard !setting.gain.isNaN else { return }
        let normalized = AppAudioSetting(
            gain: min(max(setting.gain, 0), AppAudioSetting.maxGain),
            isMuted: setting.isMuted
        )
        if normalized.isNeutral || app.processObjectIDs.isEmpty {
            release(bundleID: app.bundleID)
            return
        }
        if var entry = entries[app.bundleID], entry.app.processObjectIDs == app.processObjectIDs {
            entry.app = app
            entry.setting = normalized
            entries[app.bundleID] = entry
            if let session = entry.session {
                session.gain.setTarget(normalized)
                return
            }
            if entry.task != nil { return }
        }
        startEntry(app, setting: normalized)
    }

    func release(bundleID: String) {
        tearDown(bundleID)
        stopOutputObserverIfIdle()
    }

    func releaseAll() {
        for bundleID in Array(entries.keys) {
            tearDown(bundleID)
        }
        stopOutputObserverIfIdle()
    }

    func cleanupOrphans() {
        OrphanedTapCleanup.run()
    }
}

private extension AppAudioTapController {
    func startEntry(_ app: AppAudioApp, setting: AppAudioSetting) {
        tearDown(app.bundleID)
        nextToken &+= 1
        let token = nextToken
        let output = TapOutputDevice.current()
        // Sem saída agora: a entrada fica pendente (UID vazio) e `outputChanged` a reinicia quando uma saída surgir.
        entries[app.bundleID] = Entry(
            app: app,
            setting: setting,
            outputUID: output?.uid ?? "",
            token: token,
            session: nil,
            task: nil
        )
        ensureOutputObserver()
        guard let output else { return }
        entries[app.bundleID]?.task = Task { @MainActor [weak self] in
            await self?.activate(bundleID: app.bundleID, token: token, output: output)
        }
    }

    func activate(bundleID: String, token: UInt64, output: TapOutputDevice) async {
        guard let app = liveEntry(bundleID, token)?.app else { return }

        if permission != .granted {
            let outcome = await probe(app: app, output: output)
            guard liveEntry(bundleID, token) != nil else { return }
            switch outcome {
            case .granted:
                permission = .granted
            case .denied:
                permission = .denied
                finish(bundleID, token)
                return
            case .inconclusive:
                finish(bundleID, token)
                return
            }
        }

        guard let setting = liveEntry(bundleID, token)?.setting,
              let session = try? ProcessTapSession(
                  bundleID: bundleID,
                  processIDs: app.processObjectIDs,
                  output: output,
                  mode: .active,
                  setting: setting
              ) else {
            finish(bundleID, token)
            return
        }
        do {
            try await session.start()
        } catch {
            session.destroy()
            finish(bundleID, token)
            return
        }
        guard let latest = liveEntry(bundleID, token)?.setting else {
            session.destroy()
            return
        }
        session.gain.setTarget(latest)
        entries[bundleID]?.session = session
        entries[bundleID]?.task = nil
    }

    /// Tap sem mudo com saída silenciosa: o app toca normal e só medimos se o sinal chega.
    func probe(app: AppAudioApp, output: TapOutputDevice) async -> ProbeOutcome {
        guard let session = try? ProcessTapSession(
            bundleID: app.bundleID,
            processIDs: app.processObjectIDs,
            output: output,
            mode: .probe,
            setting: AppAudioSetting()
        ) else {
            return .inconclusive
        }
        defer { session.destroy() }
        do {
            try await session.start()
            try await Task.sleep(for: probeDuration)
        } catch {
            return .inconclusive
        }
        let isRunning = app.processObjectIDs.contains { ProcessTapSession.isRunningOutput($0) }
        return TapProbePolicy.evaluate(
            nonzeroCallbacks: session.samples.nonzeroCallbacks,
            isRunningOutput: isRunning
        )
    }

    func outputChanged() {
        guard let current = TapOutputDevice.current() else { return }
        let stale = entries.values.filter {
            TapRebuildPolicy.outputChanged(sessionOutputUID: $0.outputUID, currentOutputUID: current.uid)
        }
        for entry in stale {
            startEntry(entry.app, setting: entry.setting)
        }
    }

    private func liveEntry(_ bundleID: String, _ token: UInt64) -> Entry? {
        guard let entry = entries[bundleID], entry.token == token else { return nil }
        return entry
    }

    func finish(_ bundleID: String, _ token: UInt64) {
        guard liveEntry(bundleID, token) != nil else { return }
        entries[bundleID]?.task = nil
    }

    func tearDown(_ bundleID: String) {
        guard let entry = entries.removeValue(forKey: bundleID) else { return }
        entry.task?.cancel()
        entry.session?.destroy()
    }

    /// Listener na main queue: o bloco roda no executor do MainActor, sem hop na thread do HAL.
    func ensureOutputObserver() {
        guard outputListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.outputChanged() }
        }
        var address = defaultOutputAddress()
        let system = AudioObjectID(kAudioObjectSystemObject)
        if AudioObjectAddPropertyListenerBlock(system, &address, DispatchQueue.main, listener) == noErr {
            outputListener = listener
        }
    }

    func stopOutputObserverIfIdle() {
        guard entries.isEmpty, let listener = outputListener else { return }
        var address = defaultOutputAddress()
        let system = AudioObjectID(kAudioObjectSystemObject)
        _ = AudioObjectRemovePropertyListenerBlock(system, &address, DispatchQueue.main, listener)
        outputListener = nil
    }

    func defaultOutputAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}
