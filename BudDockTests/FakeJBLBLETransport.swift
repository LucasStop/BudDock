import CoreBluetooth
import Foundation
@testable import BudDock

/// Transporte BLE falso para exercitar o `JBLBLEClient` sem tocar no CoreBluetooth.
@MainActor
final class FakeJBLBLETransport: JBLBLETransport {
    struct ServiceDiscoveryCall: Equatable {
        let peripheralID: UUID
        let serviceUUIDs: [CBUUID]
    }

    struct CharacteristicDiscoveryCall: Equatable {
        let peripheralID: UUID
        let serviceUUID: CBUUID
        let characteristicUUIDs: [CBUUID]
    }

    struct NotifySubscriptionCall: Equatable {
        let peripheralID: UUID
        let characteristicUUID: CBUUID
        let enabled: Bool
    }

    struct WriteCall: Equatable {
        let peripheralID: UUID
        let characteristicUUID: CBUUID
        let data: Data
        let type: CBCharacteristicWriteType
    }

    private(set) var state: CBManagerState
    var onEvent: (@MainActor (JBLBLETransportEvent) -> Void)?

    private(set) var activateCount = 0
    private(set) var deactivateCount = 0
    private(set) var startScanningCount = 0
    private(set) var stopScanningCount = 0
    private(set) var connectedPeripherals: [UUID] = []
    private(set) var disconnectedPeripherals: [UUID] = []
    private(set) var serviceDiscoveries: [ServiceDiscoveryCall] = []
    private(set) var characteristicDiscoveries: [CharacteristicDiscoveryCall] = []
    private(set) var notifySubscriptions: [NotifySubscriptionCall] = []
    private(set) var writes: [WriteCall] = []

    init(state: CBManagerState = .poweredOn) {
        self.state = state
    }

    func activate() {
        activateCount += 1
    }

    func deactivate() {
        deactivateCount += 1
    }

    func startScanning() {
        startScanningCount += 1
    }

    func stopScanning() {
        stopScanningCount += 1
    }

    func connect(peripheralID: UUID) {
        connectedPeripherals.append(peripheralID)
    }

    func disconnect(peripheralID: UUID) {
        disconnectedPeripherals.append(peripheralID)
    }

    func discoverServices(_ serviceUUIDs: [CBUUID], for peripheralID: UUID) {
        serviceDiscoveries.append(
            ServiceDiscoveryCall(peripheralID: peripheralID, serviceUUIDs: serviceUUIDs)
        )
    }

    func discoverCharacteristics(
        _ characteristicUUIDs: [CBUUID],
        in serviceUUID: CBUUID,
        for peripheralID: UUID
    ) {
        characteristicDiscoveries.append(
            CharacteristicDiscoveryCall(
                peripheralID: peripheralID,
                serviceUUID: serviceUUID,
                characteristicUUIDs: characteristicUUIDs
            )
        )
    }

    func setNotifyValue(_ enabled: Bool, for characteristicUUID: CBUUID, of peripheralID: UUID) {
        notifySubscriptions.append(
            NotifySubscriptionCall(
                peripheralID: peripheralID,
                characteristicUUID: characteristicUUID,
                enabled: enabled
            )
        )
    }

    func write(
        _ data: Data,
        for characteristicUUID: CBUUID,
        of peripheralID: UUID,
        type: CBCharacteristicWriteType
    ) {
        writes.append(
            WriteCall(
                peripheralID: peripheralID,
                characteristicUUID: characteristicUUID,
                data: data,
                type: type
            )
        )
    }

    // MARK: - Simulação de eventos do rádio

    func simulateState(_ newState: CBManagerState) {
        state = newState
        onEvent?(.stateChanged(newState))
    }

    func simulateDiscovered(peripheralID: UUID, name: String?) {
        onEvent?(.discovered(peripheralID: peripheralID, name: name))
    }

    func simulateConnected(peripheralID: UUID) {
        onEvent?(.connected(peripheralID: peripheralID))
    }

    func simulateFailedToConnect(peripheralID: UUID) {
        onEvent?(.failedToConnect(peripheralID: peripheralID))
    }

    func simulateDisconnected(peripheralID: UUID) {
        onEvent?(.disconnected(peripheralID: peripheralID))
    }

    func simulateServicesDiscovered(
        peripheralID: UUID,
        serviceUUIDs: [CBUUID] = [JBLProtocol.service]
    ) {
        onEvent?(.servicesDiscovered(peripheralID: peripheralID, serviceUUIDs: serviceUUIDs))
    }

    func simulateCharacteristicsDiscovered(
        peripheralID: UUID,
        serviceUUID: CBUUID = JBLProtocol.service,
        characteristicUUIDs: [CBUUID] = [JBLProtocol.notifyCharacteristic, JBLProtocol.writeCharacteristic]
    ) {
        onEvent?(
            .characteristicsDiscovered(
                peripheralID: peripheralID,
                serviceUUID: serviceUUID,
                characteristicUUIDs: characteristicUUIDs
            )
        )
    }

    func simulateNotificationStateChanged(
        peripheralID: UUID,
        characteristicUUID: CBUUID = JBLProtocol.notifyCharacteristic,
        isNotifying: Bool = true
    ) {
        onEvent?(
            .notificationStateChanged(
                peripheralID: peripheralID,
                characteristicUUID: characteristicUUID,
                isNotifying: isNotifying
            )
        )
    }

    func simulateNotification(
        peripheralID: UUID,
        characteristicUUID: CBUUID = JBLProtocol.notifyCharacteristic,
        data: Data
    ) {
        onEvent?(
            .notificationReceived(
                peripheralID: peripheralID,
                characteristicUUID: characteristicUUID,
                data: data
            )
        )
    }

    func completeHandshake(for peripheralID: UUID) {
        simulateConnected(peripheralID: peripheralID)
        simulateServicesDiscovered(peripheralID: peripheralID)
        simulateCharacteristicsDiscovered(peripheralID: peripheralID)
        simulateNotificationStateChanged(peripheralID: peripheralID, isNotifying: true)
    }
}

/// Agendador e relógio virtual determinístico em milissegundos para testar atrasos e backoff sem `Task.sleep`.
@MainActor
final class FakeJBLBLEScheduler: JBLBLEScheduler {
    private final class Entry: JBLBLECancellable {
        let sequence: Int
        let dueMilliseconds: Int64
        let action: @MainActor () -> Void
        private(set) var isCancelled = false

        init(sequence: Int, dueMilliseconds: Int64, action: @escaping @MainActor () -> Void) {
            self.sequence = sequence
            self.dueMilliseconds = dueMilliseconds
            self.action = action
        }

        func cancel() {
            isCancelled = true
        }
    }

    private let baseDate: Date
    private var elapsedMilliseconds: Int64 = 0
    private var nextSequence = 0
    private var entries: [Entry] = []

    private(set) var scheduledDelays: [Duration] = []

    init(startDate: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.baseDate = startDate
    }

    var now: Date {
        baseDate.addingTimeInterval(Double(elapsedMilliseconds) / 1_000.0)
    }

    var activeTimerCount: Int {
        entries.filter { !$0.isCancelled }.count
    }

    func schedule(
        after delay: Duration,
        action: @escaping @MainActor () -> Void
    ) -> any JBLBLECancellable {
        scheduledDelays.append(delay)
        nextSequence += 1
        let due = elapsedMilliseconds + Self.milliseconds(for: delay)
        let entry = Entry(sequence: nextSequence, dueMilliseconds: due, action: action)
        entries.append(entry)
        return entry
    }

    func advance(by duration: Duration) {
        let target = elapsedMilliseconds + Self.milliseconds(for: duration)
        while let next = nextDueEntry(upTo: target) {
            entries.removeAll { $0.sequence == next.sequence }
            guard !next.isCancelled else { continue }
            elapsedMilliseconds = next.dueMilliseconds
            next.action()
        }
        elapsedMilliseconds = target
        entries.removeAll(where: \.isCancelled)
    }

    private func nextDueEntry(upTo target: Int64) -> Entry? {
        entries
            .filter { !$0.isCancelled && $0.dueMilliseconds <= target }
            .min { lhs, rhs in
                if lhs.dueMilliseconds != rhs.dueMilliseconds {
                    return lhs.dueMilliseconds < rhs.dueMilliseconds
                }
                return lhs.sequence < rhs.sequence
            }
    }

    private static func milliseconds(for duration: Duration) -> Int64 {
        duration.components.seconds * 1_000 + duration.components.attoseconds / 1_000_000_000_000_000
    }
}
