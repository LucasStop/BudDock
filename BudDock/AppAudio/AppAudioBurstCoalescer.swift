import Foundation

/// Apps de chamada, roteamento e produção musical ignorados por padrão porque distorcem sob tap de terceiros.
enum AppAudioDefaults {
    static let defaultIgnoredBundleIDs: Set<String> = [
        "com.apple.FaceTime", "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2",
        "net.whatsapp.WhatsApp", "com.hnc.Discord",
        "com.rogueamoeba.audiohijack", "com.rogueamoeba.Loopback",
        "com.apple.logic10", "com.apple.garageband10", "com.ableton.live",
        "com.avid.ProTools", "com.cockos.reaper", "com.image-line.flstudio"
    ]
}

/// Coalesce rajadas de eventos do CoreAudio numa única notificação por janela curta.
final class AppAudioBurstCoalescer: @unchecked Sendable {
    private let queue: DispatchQueue
    private let interval: TimeInterval
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var pendingWorkItem: DispatchWorkItem?
    private var handler: (@Sendable () -> Void)?

    init(queue: DispatchQueue, interval: TimeInterval = 0.05) {
        self.queue = queue
        self.interval = max(0, interval)
    }

    func setHandler(_ newHandler: (@Sendable () -> Void)?) {
        lock.withLock {
            generation &+= 1
            handler = newHandler
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
        }
    }

    func trigger() {
        let scheduled: (DispatchWorkItem, TimeInterval)? = lock.withLock {
            guard handler != nil, pendingWorkItem == nil else { return nil }
            let expectedGeneration = generation
            let item = DispatchWorkItem { [weak self] in self?.fire(expectedGeneration: expectedGeneration) }
            pendingWorkItem = item
            return (item, interval)
        }
        guard let (workItem, delay) = scheduled else { return }
        if delay == 0 {
            queue.async(execute: workItem)
        } else {
            queue.asyncAfter(deadline: .now() + delay, execute: workItem)
        }
    }

    func cancel() {
        lock.withLock {
            generation &+= 1
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
        }
    }

    private func fire(expectedGeneration: UInt64) {
        let currentHandler: (@Sendable () -> Void)? = lock.withLock {
            guard generation == expectedGeneration else { return nil }
            pendingWorkItem = nil
            return handler
        }
        currentHandler?()
    }
}
