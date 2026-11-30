import Foundation
import Observation

/// Fones conhecidos pelo app. O macOS mantém vários fones Bluetooth conectados mas só a saída padrão toca,
/// então a barra de menu mostra o que está tocando e os demais ficam no popover.
@MainActor
@Observable
final class DeviceRegistry {
    private(set) var devices: [any BatteryReporting]

    init(devices: [any BatteryReporting] = []) {
        self.devices = devices
    }

    func add(_ device: any BatteryReporting) {
        guard !devices.contains(where: { $0.deviceID == device.deviceID }) else { return }
        devices.append(device)
    }

    func remove(deviceID: String) {
        guard devices.contains(where: { $0.deviceID == deviceID }) else { return }
        devices.removeAll { $0.deviceID == deviceID }
    }

    /// Nomes das saídas de áudio presentes; ligado no app. Sem ele (testes), `requiresOutput` não filtra.
    @ObservationIgnored var outputNames: (() -> [String])?

    var connected: [any BatteryReporting] {
        let names = outputNames?()
        return devices.filter { device in
            guard device.isConnected else { return false }
            guard device.requiresOutput, let names else { return true }
            return names.contains { Self.matches(device, outputName: $0) }
        }
    }

    /// Só o fone conectado cuja saída é a padrão, sem cair no primeiro conectado como `primary` faz.
    func playingConnected(outputName: String?) -> (any BatteryReporting)? {
        connected.first { Self.matches($0, outputName: outputName) }
    }

    /// O fone (conectado ou não) cuja saída é a padrão; a janela usa para mostrar "aguardando a leitura" de um JBL
    /// que já toca mas ainda não anunciou a bateria.
    func playing(outputName: String?) -> (any BatteryReporting)? {
        devices.first { Self.matches($0, outputName: outputName) }
    }

    private static func matches(_ device: any BatteryReporting, outputName: String?) -> Bool {
        guard let name = outputName?.lowercased(), !name.isEmpty else { return false }
        let device = device.displayName.lowercased()
        return name.contains(device) || device.contains(name)
    }

    /// O fone cuja saída é a padrão; sem casar (ou sem saída Bluetooth), o primeiro conectado.
    /// Casa por nome porque `AudioOutput` ainda não carrega a UID; ponytail: trocar por MAC/UID quando houver
    /// um segundo fone real (3c).
    func primary(playingOutputName: String?) -> (any BatteryReporting)? {
        let online = connected
        if let match = online.first(where: { Self.matches($0, outputName: playingOutputName) }) {
            return match
        }
        return online.first
    }
}
