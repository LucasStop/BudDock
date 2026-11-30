import CoreBluetooth
import Foundation

/// Eventos que o transporte BLE entrega ao `JBLBLEClient` no `@MainActor`.
enum JBLBLETransportEvent: Equatable {
    case stateChanged(CBManagerState)
    case discovered(peripheralID: UUID, name: String?)
    case connected(peripheralID: UUID)
    case failedToConnect(peripheralID: UUID)
    case disconnected(peripheralID: UUID)
    case servicesDiscovered(peripheralID: UUID, serviceUUIDs: [CBUUID])
    case characteristicsDiscovered(peripheralID: UUID, serviceUUID: CBUUID, characteristicUUIDs: [CBUUID])
    case notificationStateChanged(peripheralID: UUID, characteristicUUID: CBUUID, isNotifying: Bool)
    case notificationReceived(peripheralID: UUID, characteristicUUID: CBUUID, data: Data)
}

/// Costura mínima sobre o CoreBluetooth para testar a máquina de estados do `JBLBLEClient` sem rádio real.
@MainActor
protocol JBLBLETransport: AnyObject {
    var state: CBManagerState { get }
    var onEvent: (@MainActor (JBLBLETransportEvent) -> Void)? { get set }

    func activate()
    func deactivate()
    func startScanning()
    func stopScanning()
    func connect(peripheralID: UUID)
    func disconnect(peripheralID: UUID)
    func discoverServices(_ serviceUUIDs: [CBUUID], for peripheralID: UUID)
    func discoverCharacteristics(
        _ characteristicUUIDs: [CBUUID],
        in serviceUUID: CBUUID,
        for peripheralID: UUID
    )
    func setNotifyValue(_ enabled: Bool, for characteristicUUID: CBUUID, of peripheralID: UUID)
    func write(
        _ data: Data,
        for characteristicUUID: CBUUID,
        of peripheralID: UUID,
        type: CBCharacteristicWriteType
    )
}

/// Timer cancelável agendado pelo `JBLBLEScheduler`.
@MainActor
protocol JBLBLECancellable: AnyObject {
    func cancel()
}

/// Agendador injetável para atrasos determinísticos nos testes sem `Task.sleep` real.
@MainActor
protocol JBLBLEScheduler: AnyObject {
    func schedule(
        after delay: Duration,
        action: @escaping @MainActor () -> Void
    ) -> any JBLBLECancellable
}

/// Implementação padrão do agendador baseada em `Task.sleep`.
@MainActor
final class TaskJBLBLEScheduler: JBLBLEScheduler {
    func schedule(
        after delay: Duration,
        action: @escaping @MainActor () -> Void
    ) -> any JBLBLECancellable {
        ScheduledTaskHandle(delay: delay, action: action)
    }
}

@MainActor
private final class ScheduledTaskHandle: JBLBLECancellable {
    private var task: Task<Void, Never>?

    init(delay: Duration, action: @escaping @MainActor () -> Void) {
        task = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}
