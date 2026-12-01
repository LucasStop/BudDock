import Foundation
@testable import BudDock

/// Fonte falsa que não notifica ao trocar a lista: os testes do modelo disparam `emitChange` à mão.
final class LocalFakeAppAudioSource: AppAudioSource, @unchecked Sendable {
    private let lock = NSLock()
    private var currentApps: [AppAudioApp]
    private var currentOpen: [AppAudioApp] = []
    private var changeHandler: (@Sendable () -> Void)?

    private(set) var activeAppsReadCount = 0
    private(set) var startObservingCount = 0
    private(set) var stopObservingCount = 0

    init(apps: [AppAudioApp] = []) {
        self.currentApps = apps
    }

    func setApps(_ apps: [AppAudioApp]) {
        lock.withLock { currentApps = apps }
    }

    func setOpen(_ apps: [AppAudioApp]) {
        lock.withLock { currentOpen = apps }
    }

    func openApps() -> [AppAudioApp] {
        lock.withLock { currentOpen }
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
}
