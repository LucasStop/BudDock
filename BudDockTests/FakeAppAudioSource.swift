import Foundation
@testable import BudDock

/// Fonte falsa de apps emitindo áudio para testes: não toca o CoreAudio e permite simular mudanças de lista.
final class FakeAppAudioSource: AppAudioSource, @unchecked Sendable {
    private let lock = NSLock()
    private var currentApps: [AppAudioApp]
    private var changeHandler: (@Sendable () -> Void)?

    private(set) var activeAppsReadCount = 0
    private(set) var startObservingCount = 0
    private(set) var stopObservingCount = 0

    var apps: [AppAudioApp] {
        get { lock.withLock { currentApps } }
        set { lock.withLock { currentApps = newValue } }
    }

    init(apps: [AppAudioApp] = []) {
        self.currentApps = apps
    }

    func activeApps() -> [AppAudioApp] {
        lock.withLock {
            activeAppsReadCount += 1
            return currentApps
        }
    }

    func startObserving(_ onChange: @escaping @Sendable () -> Void) {
        lock.withLock {
            startObservingCount += 1
            changeHandler = onChange
        }
    }

    func stopObserving() {
        lock.withLock {
            stopObservingCount += 1
            changeHandler = nil
        }
    }

    func emitChange() {
        let handler = lock.withLock { changeHandler }
        handler?()
    }

    func setApps(_ newApps: [AppAudioApp], notify: Bool = true) {
        let handler: (@Sendable () -> Void)? = lock.withLock {
            currentApps = newApps
            return notify ? changeHandler : nil
        }
        handler?()
    }
}
