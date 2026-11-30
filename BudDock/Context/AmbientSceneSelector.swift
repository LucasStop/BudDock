import Foundation
import QCYKit

/// Faixa de ruído ambiente medida pelo microfone do Mac.
enum AmbientBand: String, CaseIterable, Codable, Equatable, Sendable {
    case quiet, moderate, loud
}

/// Cena de ANC (submodo + nível 1...3) aplicada quando o ambiente cai numa faixa.
struct AmbientTarget: Codable, Equatable, Sendable {
    var subModeRaw: UInt8
    var level: UInt8

    init(subMode: QCYANCSubMode, level: UInt8) {
        self.subModeRaw = subMode.rawValue
        self.level = level
    }

    var subMode: QCYANCSubMode { QCYANCSubMode(rawValue: subModeRaw) ?? .adaptive }
}

/// Preferências do ANC automático por ruído (T19). Padrões são estimativa, por isso tudo é editável.
struct AmbientNoiseSettings: Codable, Equatable, Sendable {
    var enabled = false
    var quiet = AmbientTarget(subMode: .indoor, level: 2)
    var moderate = AmbientTarget(subMode: .commuting, level: 2)
    var loud = AmbientTarget(subMode: .noisy, level: 3)
    /// 1 (baixa), 2 (média), 3 (alta): desloca os limiares em 5 dB por degrau.
    var sensitivity = 2
    var cooldownSeconds = 10
    var pauseDuringCalls = true

    static let `default` = AmbientNoiseSettings()

    func target(for band: AmbientBand) -> AmbientTarget {
        switch band {
        case .quiet: quiet
        case .moderate: moderate
        case .loud: loud
        }
    }
}

/// Política pura: transforma leituras de nível (dBFS do microfone) em troca de faixa, com média móvel,
/// histerese e cooldown. Não toca em fone nem microfone.
struct AmbientSceneSelector: Sendable {
    // ponytail: limiares fixos em dBFS relativo (não é SPL calibrado); calibrar por Mac se o padrão errar.
    static let moderateThreshold: Float = -50
    static let loudThreshold: Float = -35
    static let hysteresis: Float = 4
    static let windowSize = 3

    var settings: AmbientNoiseSettings
    private(set) var band: AmbientBand?
    private var lastChange: Date?
    private var window: [Float] = []

    init(settings: AmbientNoiseSettings = .default) {
        self.settings = settings
    }

    /// Devolve a nova faixa só quando ela muda e o cooldown já passou; a primeira leitura classifica na hora.
    mutating func ingest(level: Float, now: Date) -> AmbientBand? {
        window.append(level)
        if window.count > Self.windowSize { window.removeFirst() }
        let average = window.reduce(0, +) / Float(window.count)
        let candidate = classify(average)

        guard candidate != band else { return nil }
        if band != nil, let lastChange,
           now.timeIntervalSince(lastChange) < TimeInterval(settings.cooldownSeconds) {
            return nil
        }
        band = candidate
        lastChange = now
        return candidate
    }

    /// Esquece a faixa atual (ex.: escrita no fone falhou) para reclassificar na próxima leitura.
    mutating func forget() {
        band = nil
        lastChange = nil
        window = []
    }

    private func classify(_ level: Float) -> AmbientBand {
        let shift = Float(2 - settings.sensitivity) * 5
        var moderate = Self.moderateThreshold + shift
        var loud = Self.loudThreshold + shift
        if band == .moderate || band == .loud { moderate -= Self.hysteresis }
        if band == .loud { loud -= Self.hysteresis }
        if level > loud { return .loud }
        if level > moderate { return .moderate }
        return .quiet
    }
}
