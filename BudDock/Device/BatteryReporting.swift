import Foundation

/// Uma leitura de bateria de um dispositivo: um lado do fone, o estojo ou a bateria única de um fone sem lados.
struct BatteryComponent: Equatable, Hashable, Sendable {
    enum Kind: String, CaseIterable, Hashable, Sendable {
        case left
        case right
        case `case`
        case single
    }

    let kind: Kind
    let percent: Int
    let isCharging: Bool
}

/// O que a interface e os alertas precisam de um fone, qualquer que seja o protocolo por baixo.
/// `batteries` só traz leituras válidas: lado sem leitura (0% ou `nil`) fica de fora, não vira "bateria vazia".
@MainActor
protocol BatteryReporting: AnyObject {
    var deviceID: String { get }
    var displayName: String { get }
    var isConnected: Bool { get }
    var batteries: [BatteryComponent] { get }
    /// Fone sem sinal próprio de desconexão (o JBL só anuncia por BLE): só vale conectado enquanto a saída de áudio
    /// dele existir no sistema.
    var requiresOutput: Bool { get }
}

extension BatteryReporting {
    var requiresOutput: Bool { false }
}

/// Texto e largura do rótulo da barra de menu a partir dos componentes.
enum BatteryLabel {
    /// `L 95%`, `R 80%` ou os dois com " · "; vazio sem leitura. Ignora o estojo para não inflar a barra.
    static func text(for components: [BatteryComponent]) -> String {
        visible(components).map { "\(shortName($0.kind)) \($0.percent)%" }.joined(separator: " · ")
    }

    /// Largura fixa por quantidade de componentes visíveis: mudar tamanho desloca o popover do `MenuBarExtra`.
    static func width(for components: [BatteryComponent]) -> CGFloat? {
        switch visible(components).count {
        case 0: nil
        case 1: 84
        default: 136
        }
    }

    private static func visible(_ components: [BatteryComponent]) -> [BatteryComponent] {
        components.filter { $0.kind != .case }
    }

    private static func shortName(_ kind: BatteryComponent.Kind) -> String {
        switch kind {
        case .left: "L"
        case .right: "R"
        case .case: "C"
        case .single: "B"
        }
    }
}
