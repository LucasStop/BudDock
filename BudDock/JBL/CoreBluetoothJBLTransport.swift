import CoreBluetooth
import Foundation

/// Transporte CoreBluetooth real do canal proprietário JBL, rodando na fila principal.
/// Fica inerte até `activate()` para não disparar permissão nem XPC de Bluetooth na criação do cliente.
@MainActor
final class CoreBluetoothJBLTransport: NSObject, JBLBLETransport {
    var onEvent: (@MainActor (JBLBLETransportEvent) -> Void)?

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]

    var state: CBManagerState {
        central?.state ?? .unknown
    }

    func activate() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func deactivate() {
        guard let central else {
            peripherals.removeAll()
            return
        }
        if central.state == .poweredOn {
            central.stopScan()
            for peripheral in peripherals.values {
                peripheral.delegate = nil
                if peripheral.state == .connected || peripheral.state == .connecting {
                    central.cancelPeripheralConnection(peripheral)
                }
            }
        } else {
            for peripheral in peripherals.values {
                peripheral.delegate = nil
            }
        }
        central.delegate = nil
        self.central = nil
        peripherals.removeAll()
    }

    func startScanning() {
        guard let central, central.state == .poweredOn else { return }
        // Periférico com link GATT já aberto pelo macOS não anuncia; entregamos antes do scan sem filtro.
        for peripheral in central.retrieveConnectedPeripherals(withServices: [JBLProtocol.service]) {
            onEvent?(.discovered(peripheralID: peripheral.identifier, name: peripheral.name))
        }
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func stopScanning() {
        guard let central, central.state == .poweredOn else { return }
        central.stopScan()
    }

    func connect(peripheralID: UUID) {
        guard let central, central.state == .poweredOn,
              let peripheral = resolvePeripheral(peripheralID, central: central)
        else { return }
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }

    func disconnect(peripheralID: UUID) {
        guard let peripheral = peripherals.removeValue(forKey: peripheralID) else { return }
        peripheral.delegate = nil
        guard let central, central.state == .poweredOn else { return }
        if peripheral.state == .connected || peripheral.state == .connecting {
            central.cancelPeripheralConnection(peripheral)
        }
    }

    func discoverServices(_ serviceUUIDs: [CBUUID], for peripheralID: UUID) {
        peripherals[peripheralID]?.discoverServices(serviceUUIDs)
    }

    func discoverCharacteristics(
        _ characteristicUUIDs: [CBUUID],
        in serviceUUID: CBUUID,
        for peripheralID: UUID
    ) {
        guard let peripheral = peripherals[peripheralID],
              let service = peripheral.services?.first(where: { $0.uuid == serviceUUID })
        else { return }
        peripheral.discoverCharacteristics(characteristicUUIDs, for: service)
    }

    func setNotifyValue(_ enabled: Bool, for characteristicUUID: CBUUID, of peripheralID: UUID) {
        guard let peripheral = peripherals[peripheralID],
              let target = characteristic(characteristicUUID, of: peripheral)
        else { return }
        peripheral.setNotifyValue(enabled, for: target)
    }

    func write(
        _ data: Data,
        for characteristicUUID: CBUUID,
        of peripheralID: UUID,
        type: CBCharacteristicWriteType
    ) {
        guard let peripheral = peripherals[peripheralID],
              let target = characteristic(characteristicUUID, of: peripheral)
        else { return }
        peripheral.writeValue(data, for: target, type: type)
    }

    private func resolvePeripheral(_ peripheralID: UUID, central: CBCentralManager) -> CBPeripheral? {
        if let cached = peripherals[peripheralID] {
            return cached
        }
        if let retrieved = central.retrievePeripherals(withIdentifiers: [peripheralID]).first {
            peripherals[peripheralID] = retrieved
            return retrieved
        }
        return nil
    }

    private func characteristic(_ uuid: CBUUID, of peripheral: CBPeripheral) -> CBCharacteristic? {
        peripheral.services?
            .flatMap { $0.characteristics ?? [] }
            .first { $0.uuid == uuid }
    }

    private func isActiveCentral(_ centralID: ObjectIdentifier) -> Bool {
        central.map(ObjectIdentifier.init) == centralID
    }

    private func isTrackedPeripheral(_ objectID: ObjectIdentifier, for peripheralID: UUID) -> Bool {
        peripherals[peripheralID].map(ObjectIdentifier.init) == objectID
    }
}

extension CoreBluetoothJBLTransport: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let centralID = ObjectIdentifier(central)
        let currentState = central.state
        // `CBCentralManager` roda com `queue: .main`; extraímos só valores `Sendable` antes de entrar no `@MainActor`.
        MainActor.assumeIsolated {
            guard isActiveCentral(centralID) else { return }
            onEvent?(.stateChanged(currentState))
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let centralID = ObjectIdentifier(central)
        let peripheralID = peripheral.identifier
        let advertised = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (advertised?.isEmpty == false ? advertised : nil) ?? peripheral.name
        MainActor.assumeIsolated {
            guard isActiveCentral(centralID) else { return }
            onEvent?(.discovered(peripheralID: peripheralID, name: name))
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let centralID = ObjectIdentifier(central)
        let peripheralID = peripheral.identifier
        MainActor.assumeIsolated {
            guard isActiveCentral(centralID) else { return }
            onEvent?(.connected(peripheralID: peripheralID))
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: (any Error)?
    ) {
        let centralID = ObjectIdentifier(central)
        let peripheralID = peripheral.identifier
        MainActor.assumeIsolated {
            guard isActiveCentral(centralID) else { return }
            onEvent?(.failedToConnect(peripheralID: peripheralID))
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: (any Error)?
    ) {
        let centralID = ObjectIdentifier(central)
        let peripheralID = peripheral.identifier
        MainActor.assumeIsolated {
            guard isActiveCentral(centralID) else { return }
            onEvent?(.disconnected(peripheralID: peripheralID))
        }
    }
}

extension CoreBluetoothJBLTransport: CBPeripheralDelegate {
    /// Erro de descoberta ou assinatura deixaria o fone conectado e nunca pronto: cancelar cai no `didDisconnect`
    /// e entra no backoff de reconexão do cliente.
    nonisolated private func abortSetup(of peripheral: CBPeripheral) {
        let peripheralID = peripheral.identifier
        MainActor.assumeIsolated { disconnect(peripheralID: peripheralID) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard error == nil else { return abortSetup(of: peripheral) }
        let objectID = ObjectIdentifier(peripheral)
        let peripheralID = peripheral.identifier
        let serviceStrings = peripheral.services?.map(\.uuid.uuidString) ?? []
        MainActor.assumeIsolated {
            guard isTrackedPeripheral(objectID, for: peripheralID) else { return }
            let uuids = serviceStrings.map(CBUUID.init(string:))
            onEvent?(.servicesDiscovered(peripheralID: peripheralID, serviceUUIDs: uuids))
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: (any Error)?
    ) {
        guard error == nil else { return abortSetup(of: peripheral) }
        let objectID = ObjectIdentifier(peripheral)
        let peripheralID = peripheral.identifier
        let serviceString = service.uuid.uuidString
        let characteristicStrings = service.characteristics?.map(\.uuid.uuidString) ?? []
        MainActor.assumeIsolated {
            guard isTrackedPeripheral(objectID, for: peripheralID) else { return }
            onEvent?(
                .characteristicsDiscovered(
                    peripheralID: peripheralID,
                    serviceUUID: CBUUID(string: serviceString),
                    characteristicUUIDs: characteristicStrings.map(CBUUID.init(string:))
                )
            )
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        guard error == nil else { return abortSetup(of: peripheral) }
        let objectID = ObjectIdentifier(peripheral)
        let peripheralID = peripheral.identifier
        let characteristicString = characteristic.uuid.uuidString
        let isNotifying = characteristic.isNotifying
        MainActor.assumeIsolated {
            guard isTrackedPeripheral(objectID, for: peripheralID) else { return }
            onEvent?(
                .notificationStateChanged(
                    peripheralID: peripheralID,
                    characteristicUUID: CBUUID(string: characteristicString),
                    isNotifying: isNotifying
                )
            )
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        guard error == nil, let data = characteristic.value else { return }
        let objectID = ObjectIdentifier(peripheral)
        let peripheralID = peripheral.identifier
        let characteristicString = characteristic.uuid.uuidString
        MainActor.assumeIsolated {
            guard isTrackedPeripheral(objectID, for: peripheralID) else { return }
            onEvent?(
                .notificationReceived(
                    peripheralID: peripheralID,
                    characteristicUUID: CBUUID(string: characteristicString),
                    data: data
                )
            )
        }
    }
}
