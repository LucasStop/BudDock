import Foundation

/// Liga o `JBLLink` ao `DeviceRegistry`: registra cada JBL descoberto, entrega leituras e agenda reperguntas.
@MainActor
final class JBLDiscovery {
    /// Agenda execuções periódicas no `MainActor` e devolve um cancelador; nos testes roda sem `Task.sleep`.
    typealias PeriodicScheduler = @MainActor (
        _ interval: TimeInterval,
        _ tick: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void

    private let link: any JBLLink
    private let registry: DeviceRegistry
    private let notifier: any BatteryNotifying
    private let alertSettings: @MainActor () -> BatteryAlertSettings
    private let now: () -> Date
    private let queryInterval: TimeInterval
    private let scheduler: PeriodicScheduler

    private var devices: [UUID: JBLDevice] = [:]
    private var deviceOrder: [UUID] = []
    private var eventTask: Task<Void, Never>?
    private var cancelQuery: (@MainActor () -> Void)?
    private var isStarted = false

    init(
        link: any JBLLink,
        registry: DeviceRegistry,
        notifier: any BatteryNotifying = NoOpBatteryNotifier(),
        alertSettings: @escaping @MainActor () -> BatteryAlertSettings = { .allEnabled },
        now: @escaping () -> Date = Date.init,
        queryInterval: TimeInterval = JBLProtocol.queryInterval,
        scheduler: @escaping PeriodicScheduler = JBLDiscovery.defaultScheduler
    ) {
        self.link = link
        self.registry = registry
        self.notifier = notifier
        self.alertSettings = alertSettings
        self.now = now
        self.queryInterval = queryInterval
        self.scheduler = scheduler
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        link.start()
        eventTask = Task { [weak self] in
            guard let link = self?.link else { return }
            for await event in link.events {
                guard !Task.isCancelled, let self else { return }
                self.handle(event)
            }
        }
        cancelQuery = scheduler(queryInterval) { [weak self] in
            self?.pollDevices()
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        eventTask?.cancel()
        eventTask = nil
        cancelQuery?()
        cancelQuery = nil
        link.stop()
    }

    private func handle(_ event: JBLLinkEvent) {
        guard isStarted else { return }
        switch event {
        case .discovered(let peripheralID, let name):
            _ = registerDevice(for: peripheralID, name: name)
        case .reading(let reading):
            let device = registerDevice(for: reading.peripheralID, name: reading.name)
            device.receive(reading)
        case .disconnected(let peripheralID):
            devices[peripheralID]?.markDisconnected()
        }
    }

    private func registerDevice(for peripheralID: UUID, name: String) -> JBLDevice {
        if let existing = devices[peripheralID] {
            return existing
        }
        let device = JBLDevice(
            peripheralID: peripheralID,
            name: name,
            notifier: notifier,
            alertSettings: alertSettings,
            now: now
        )
        devices[peripheralID] = device
        deviceOrder.append(peripheralID)
        registry.add(device)
        return device
    }

    private func pollDevices() {
        guard isStarted else { return }
        for peripheralID in deviceOrder {
            devices[peripheralID]?.refreshExpiry()
            link.requestBattery(for: peripheralID)
        }
    }

    static func defaultScheduler(
        interval: TimeInterval,
        tick: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        let task = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { return }
                tick()
            }
        }
        return { task.cancel() }
    }
}
