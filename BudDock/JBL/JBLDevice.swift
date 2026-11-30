import Foundation
import Observation

/// Adaptador de um fone JBL descoberto pelo canal BLE para o modelo comum `BatteryReporting`.
@MainActor
@Observable
final class JBLDevice: BatteryReporting {
    let peripheralID: UUID
    let deviceID: String
    private(set) var displayName: String
    private(set) var batteries: [BatteryComponent] = []
    /// Estado observável atualizado ao receber leitura, desconectar ou expirar, para a UI reagir à expiração.
    private var hasFreshReading = false

    @ObservationIgnored private let notifier: any BatteryNotifying
    @ObservationIgnored private let alertSettings: @MainActor () -> BatteryAlertSettings
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var alertPolicy = BatteryAlertPolicy()
    /// Observável: a janela mostra "atualizado há …" a partir dele.
    private(set) var lastReadingAt: Date?
    @ObservationIgnored private var isDisconnected = false

    init(
        peripheralID: UUID,
        name: String,
        notifier: any BatteryNotifying = NoOpBatteryNotifier(),
        alertSettings: @escaping @MainActor () -> BatteryAlertSettings = { .allEnabled },
        now: @escaping () -> Date = Date.init
    ) {
        self.peripheralID = peripheralID
        self.deviceID = "jbl.\(peripheralID.uuidString.lowercased())"
        self.displayName = Self.normalizedName(name)
        self.notifier = notifier
        self.alertSettings = alertSettings
        self.now = now
    }

    var requiresOutput: Bool { true }

    var isConnected: Bool {
        hasFreshReading && isWithinLifetime()
    }

    func receive(_ reading: JBLReading) {
        guard reading.peripheralID == peripheralID else { return }
        let normalized = Self.normalizedName(reading.name)
        if !normalized.isEmpty, normalized != displayName {
            displayName = normalized
        }
        batteries = reading.batteries
        lastReadingAt = reading.receivedAt
        isDisconnected = false
        refreshExpiry()
        for alert in alertPolicy.evaluate(deviceID: deviceID, components: batteries, settings: alertSettings()) {
            notifier.notify(alert)
        }
    }

    func markDisconnected() {
        isDisconnected = true
        refreshExpiry()
    }

    func refreshExpiry() {
        let fresh = isWithinLifetime()
        if hasFreshReading != fresh {
            hasFreshReading = fresh
        }
    }

    private func isWithinLifetime() -> Bool {
        guard !isDisconnected, let lastReadingAt else { return false }
        return now().timeIntervalSince(lastReadingAt) < JBLProtocol.readingLifetime
    }

    /// O periférico BLE dos JBL anuncia com sufixo `-LE`, diferente do nome da saída de áudio no macOS.
    static func normalizedName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasSuffix("-le") {
            return String(trimmed.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }
}
