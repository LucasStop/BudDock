import Foundation
import QCYKit

/// Faixa de alerta de bateria baixa: aviso em 20% ou crítico em 10%.
enum BatteryAlertSeverity: Int, Hashable, Sendable {
    case low = 20
    case critical = 10

    /// Histerese acima do limite para rearmar o alerta sem oscilar em torno da borda.
    static let hysteresis = 5

    var threshold: Int { rawValue }
    var rearmThreshold: Int { threshold + Self.hysteresis }
}

/// Evento de notificação decidido pela política para um componente de um dispositivo.
struct BatteryAlert: Equatable, Sendable {
    let kind: BatteryComponent.Kind
    let severity: BatteryAlertSeverity
    let percent: Int
    var deviceID = ""
}

/// Quais limites de alerta estão habilitados nas preferências do usuário.
struct BatteryAlertSettings: Equatable, Sendable {
    var lowEnabled: Bool
    var criticalEnabled: Bool

    static let allEnabled = BatteryAlertSettings(lowEnabled: true, criticalEnabled: true)
    static let allDisabled = BatteryAlertSettings(lowEnabled: false, criticalEnabled: false)
}

/// Política pura de disparo e rearme de alertas de bateria baixa por dispositivo e componente (US-11).
///
/// Para cada componente (`L`, `R`, estojo, único) de cada dispositivo e cada limite (20% e 10%), dispara no máximo
/// uma vez quando o nível cai para `<= limite` sem estar carregando. Rearma quando o componente começa a carregar
/// ou sobe acima de `limite + 5`. Componentes sem leitura (`0%`) são ignorados; se os dois limites cruzam no mesmo
/// evento, prevalece o crítico.
struct BatteryAlertPolicy: Sendable {
    private struct ComponentState: Sendable {
        var firedLow = false
        var firedCritical = false
    }

    private var states: [String: ComponentState] = [:]

    mutating func evaluate(state: QCYState, settings: BatteryAlertSettings) -> [BatteryAlert] {
        evaluate(left: state.left, right: state.right, settings: settings)
    }

    mutating func evaluate(
        left: QCYBatteryLevel?,
        right: QCYBatteryLevel?,
        settings: BatteryAlertSettings
    ) -> [BatteryAlert] {
        let components = [(BatteryComponent.Kind.left, left), (.right, right)].compactMap { kind, level in
            level.map { BatteryComponent(kind: kind, percent: $0.percent, isCharging: $0.isCharging) }
        }
        return evaluate(deviceID: "", components: components, settings: settings)
    }

    /// `components` traz só os componentes com leitura; os ausentes mantêm o estado de disparo anterior.
    mutating func evaluate(
        deviceID: String,
        components: [BatteryComponent],
        settings: BatteryAlertSettings
    ) -> [BatteryAlert] {
        components.compactMap { component in
            let key = "\(deviceID)/\(component.kind.rawValue)"
            var state = states[key] ?? ComponentState()
            defer { states[key] = state }
            return evaluate(component, deviceID: deviceID, settings: settings, state: &state)
        }
    }

    private func evaluate(
        _ component: BatteryComponent,
        deviceID: String,
        settings: BatteryAlertSettings,
        state: inout ComponentState
    ) -> BatteryAlert? {
        guard component.percent > 0 else { return nil }

        if component.isCharging {
            state.firedLow = false
            state.firedCritical = false
            return nil
        }

        if component.percent > BatteryAlertSeverity.low.rearmThreshold {
            state.firedLow = false
        }
        if component.percent > BatteryAlertSeverity.critical.rearmThreshold {
            state.firedCritical = false
        }

        let shouldFireCritical = settings.criticalEnabled
            && !state.firedCritical
            && component.percent <= BatteryAlertSeverity.critical.threshold

        if shouldFireCritical {
            state.firedCritical = true
            state.firedLow = true
            return BatteryAlert(
                kind: component.kind, severity: .critical, percent: component.percent, deviceID: deviceID
            )
        }

        let shouldFireLow = settings.lowEnabled
            && !state.firedLow
            && component.percent <= BatteryAlertSeverity.low.threshold

        if shouldFireLow {
            state.firedLow = true
            return BatteryAlert(kind: component.kind, severity: .low, percent: component.percent, deviceID: deviceID)
        }

        return nil
    }
}
