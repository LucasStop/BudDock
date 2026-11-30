import CoreBluetooth
import Foundation

private enum JBLConnectionPhase {
    case idle
    case connecting
    case connected
    case waitingToReconnect
}

private struct JBLPeripheralSession {
    let name: String
    var phase: JBLConnectionPhase = .idle
    var isReady = false
    var reconnectAttempt = 0
    var initialQueryTimer: (any JBLBLECancellable)?
    var reconnectTimer: (any JBLBLECancellable)?
}

/// Cliente BLE proprietário dos fones JBL (Tune Flex, Tune 230NC TWS).
/// Mantém a máquina de estados em `@MainActor` atrás de `JBLBLETransport` para testes determinísticos sem rádio real.
@MainActor
final class JBLBLEClient: JBLLink {
    private static let namePrefix = "JBL"
    private static let initialQueryDelay: Duration = .seconds(1)
    private static let baseReconnectSeconds = 2
    private static let maxReconnectSeconds = 60
    private static let maxBackoffExponent = 5

    private(set) var events: AsyncStream<JBLLinkEvent>
    private var continuation: AsyncStream<JBLLinkEvent>.Continuation

    private let transport: any JBLBLETransport
    private let parse: (Data) -> [BatteryComponent]?
    private let now: () -> Date
    private let scheduler: any JBLBLEScheduler

    private var isRunning = false
    private var isScanning = false
    private var peripherals: [UUID: JBLPeripheralSession] = [:]

    convenience init() {
        self.init(transport: CoreBluetoothJBLTransport())
    }

    init(
        transport: any JBLBLETransport,
        parse: @escaping (Data) -> [BatteryComponent]? = JBLBatteryFrame.parse,
        now: @escaping () -> Date = Date.init,
        scheduler: any JBLBLEScheduler = TaskJBLBLEScheduler()
    ) {
        self.transport = transport
        self.parse = parse
        self.now = now
        self.scheduler = scheduler
        (events, continuation) = AsyncStream<JBLLinkEvent>.makeStream()
        self.transport.onEvent = { [weak self] event in
            self?.handle(event)
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        transport.activate()
        if transport.state == .poweredOn {
            beginScanningIfNeeded()
        }
    }

    func stop() {
        isRunning = false
        if isScanning {
            isScanning = false
            transport.stopScanning()
        }
        for (peripheralID, session) in peripherals {
            session.initialQueryTimer?.cancel()
            session.reconnectTimer?.cancel()
            if session.phase == .connecting || session.phase == .connected {
                transport.disconnect(peripheralID: peripheralID)
            }
        }
        peripherals.removeAll()
        transport.deactivate()
        continuation.finish()
        (events, continuation) = AsyncStream<JBLLinkEvent>.makeStream()
    }

    func requestBattery(for peripheralID: UUID) {
        guard isRunning,
              transport.state == .poweredOn,
              let session = peripherals[peripheralID],
              session.phase == .connected,
              session.isReady
        else { return }
        transport.write(
            JBLProtocol.queryBattery,
            for: JBLProtocol.writeCharacteristic,
            of: peripheralID,
            type: .withResponse
        )
    }

    static func reconnectDelay(forAttempt attempt: Int) -> Duration {
        let exponent = min(max(attempt, 0), maxBackoffExponent)
        let seconds = min(baseReconnectSeconds * (1 << exponent), maxReconnectSeconds)
        return .seconds(seconds)
    }
}

private extension JBLBLEClient {
    func handle(_ event: JBLBLETransportEvent) {
        guard isRunning else { return }
        switch event {
        case .stateChanged(let state):
            handleStateChanged(state)
        case .discovered(let peripheralID, let name):
            handleDiscovered(peripheralID: peripheralID, name: name)
        case .connected(let peripheralID):
            handleConnected(peripheralID: peripheralID)
        case .failedToConnect(let peripheralID):
            scheduleReconnect(for: peripheralID)
        case .disconnected(let peripheralID):
            handleDisconnected(peripheralID: peripheralID)
        default:
            handleGATTEvent(event)
        }
    }

    func handleGATTEvent(_ event: JBLBLETransportEvent) {
        switch event {
        case .servicesDiscovered(let peripheralID, let serviceUUIDs):
            handleServicesDiscovered(peripheralID: peripheralID, serviceUUIDs: serviceUUIDs)
        case .characteristicsDiscovered(let peripheralID, let serviceUUID, let characteristicUUIDs):
            handleCharacteristicsDiscovered(
                peripheralID: peripheralID,
                serviceUUID: serviceUUID,
                characteristicUUIDs: characteristicUUIDs
            )
        case .notificationStateChanged(let peripheralID, let characteristicUUID, let isNotifying):
            handleNotificationStateChanged(
                peripheralID: peripheralID,
                characteristicUUID: characteristicUUID,
                isNotifying: isNotifying
            )
        case .notificationReceived(let peripheralID, let characteristicUUID, let data):
            handleNotificationReceived(
                peripheralID: peripheralID,
                characteristicUUID: characteristicUUID,
                data: data
            )
        default:
            break
        }
    }

    func beginScanningIfNeeded() {
        guard isRunning, !isScanning, transport.state == .poweredOn else { return }
        isScanning = true
        transport.startScanning()
    }

    func handleStateChanged(_ state: CBManagerState) {
        if state == .poweredOn {
            beginScanningIfNeeded()
            return
        }
        isScanning = false
        for (peripheralID, var session) in peripherals {
            session.initialQueryTimer?.cancel()
            session.initialQueryTimer = nil
            session.reconnectTimer?.cancel()
            session.reconnectTimer = nil
            let wasConnected = (session.phase == .connected)
            session.phase = .idle
            session.isReady = false
            session.reconnectAttempt = 0
            peripherals[peripheralID] = session
            if wasConnected {
                continuation.yield(.disconnected(peripheralID: peripheralID))
            }
        }
    }

    func handleDiscovered(peripheralID: UUID, name: String?) {
        guard transport.state == .poweredOn,
              let name,
              name.hasPrefix(Self.namePrefix)
        else { return }

        if var existing = peripherals[peripheralID] {
            guard existing.phase == .idle else { return }
            existing.phase = .connecting
            peripherals[peripheralID] = existing
            transport.connect(peripheralID: peripheralID)
            return
        }

        peripherals[peripheralID] = JBLPeripheralSession(name: name, phase: .connecting)
        continuation.yield(.discovered(peripheralID: peripheralID, name: name))
        transport.connect(peripheralID: peripheralID)
    }

    func handleConnected(peripheralID: UUID) {
        guard var session = peripherals[peripheralID] else { return }
        session.initialQueryTimer?.cancel()
        session.initialQueryTimer = nil
        session.reconnectTimer?.cancel()
        session.reconnectTimer = nil
        session.phase = .connected
        session.isReady = false
        session.reconnectAttempt = 0
        peripherals[peripheralID] = session
        transport.discoverServices([JBLProtocol.service], for: peripheralID)
    }

    func handleDisconnected(peripheralID: UUID) {
        guard peripherals[peripheralID] != nil else { return }
        continuation.yield(.disconnected(peripheralID: peripheralID))
        scheduleReconnect(for: peripheralID)
    }

    func handleServicesDiscovered(peripheralID: UUID, serviceUUIDs: [CBUUID]) {
        guard let session = peripherals[peripheralID],
              session.phase == .connected,
              serviceUUIDs.contains(JBLProtocol.service)
        else { return }
        transport.discoverCharacteristics(
            [JBLProtocol.notifyCharacteristic, JBLProtocol.writeCharacteristic],
            in: JBLProtocol.service,
            for: peripheralID
        )
    }

    func handleCharacteristicsDiscovered(
        peripheralID: UUID,
        serviceUUID: CBUUID,
        characteristicUUIDs: [CBUUID]
    ) {
        guard let session = peripherals[peripheralID],
              session.phase == .connected,
              serviceUUID == JBLProtocol.service,
              characteristicUUIDs.contains(JBLProtocol.notifyCharacteristic),
              characteristicUUIDs.contains(JBLProtocol.writeCharacteristic)
        else { return }
        transport.setNotifyValue(true, for: JBLProtocol.notifyCharacteristic, of: peripheralID)
    }

    func handleNotificationStateChanged(
        peripheralID: UUID,
        characteristicUUID: CBUUID,
        isNotifying: Bool
    ) {
        guard var session = peripherals[peripheralID],
              session.phase == .connected,
              characteristicUUID == JBLProtocol.notifyCharacteristic,
              isNotifying,
              !session.isReady
        else { return }

        session.isReady = true
        transport.write(
            JBLProtocol.enableNotifications,
            for: JBLProtocol.writeCharacteristic,
            of: peripheralID,
            type: .withResponse
        )
        session.initialQueryTimer?.cancel()
        session.initialQueryTimer = scheduler.schedule(after: Self.initialQueryDelay) { [weak self] in
            self?.sendInitialBatteryQuery(for: peripheralID)
        }
        peripherals[peripheralID] = session
    }

    func sendInitialBatteryQuery(for peripheralID: UUID) {
        guard isRunning,
              transport.state == .poweredOn,
              var session = peripherals[peripheralID],
              session.phase == .connected,
              session.isReady
        else { return }
        session.initialQueryTimer = nil
        peripherals[peripheralID] = session
        transport.write(
            JBLProtocol.queryBattery,
            for: JBLProtocol.writeCharacteristic,
            of: peripheralID,
            type: .withResponse
        )
    }

    func handleNotificationReceived(peripheralID: UUID, characteristicUUID: CBUUID, data: Data) {
        guard let session = peripherals[peripheralID],
              session.phase == .connected,
              characteristicUUID == JBLProtocol.notifyCharacteristic,
              let batteries = parse(data)
        else { return }
        let reading = JBLReading(
            peripheralID: peripheralID,
            name: session.name,
            batteries: batteries,
            receivedAt: now()
        )
        continuation.yield(.reading(reading))
    }

    func scheduleReconnect(for peripheralID: UUID) {
        guard isRunning, var session = peripherals[peripheralID] else { return }
        session.initialQueryTimer?.cancel()
        session.initialQueryTimer = nil
        session.reconnectTimer?.cancel()
        session.reconnectTimer = nil
        session.isReady = false

        guard transport.state == .poweredOn else {
            session.phase = .idle
            peripherals[peripheralID] = session
            return
        }

        let delay = Self.reconnectDelay(forAttempt: session.reconnectAttempt)
        session.reconnectAttempt += 1
        session.phase = .waitingToReconnect
        session.reconnectTimer = scheduler.schedule(after: delay) { [weak self] in
            self?.performReconnect(for: peripheralID)
        }
        peripherals[peripheralID] = session
    }

    func performReconnect(for peripheralID: UUID) {
        guard isRunning,
              transport.state == .poweredOn,
              var session = peripherals[peripheralID],
              session.phase == .waitingToReconnect
        else { return }
        session.reconnectTimer = nil
        session.phase = .connecting
        peripherals[peripheralID] = session
        transport.connect(peripheralID: peripheralID)
    }
}
