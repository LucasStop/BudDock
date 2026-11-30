import Foundation
import Observation

/// Fones conhecidos pelo app. O macOS mantém vários fones Bluetooth conectados mas só a saída padrão toca,
/// então a barra de menu mostra o que está tocando e os demais ficam no popover.
@MainActor
@Observable
final class DeviceRegistry {
    @ObservationIgnored let devices: [any BatteryReporting]

    init(devices: [any BatteryReporting]) {
        self.devices = devices
    }

    var connected: [any BatteryReporting] { devices.filter(\.isConnected) }

    /// O fone cuja saída é a padrão; sem casar (ou sem saída Bluetooth), o primeiro conectado.
    /// Casa por nome porque `AudioOutput` ainda não carrega a UID; ponytail: trocar por MAC/UID quando houver
    /// um segundo fone real (3c).
    func primary(playingOutputName: String?) -> (any BatteryReporting)? {
        let online = connected
        if let name = playingOutputName?.lowercased(), !name.isEmpty,
           let match = online.first(where: {
               let device = $0.displayName.lowercased()
               return name.contains(device) || device.contains(name)
           }) {
            return match
        }
        return online.first
    }
}
