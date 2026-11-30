import Foundation
import QCYKit

/// Controles de cancelamento de ruído e transparência (`0x17`) no `QCYViewModel`.
extension QCYViewModel {
    func select(_ choice: QCYANCChoice) {
        guard !areControlsDisabled, choice != ancChoice else { return }
        let packet: QCYPacket
        switch choice {
        case .anc:
            packet = .anc(lastANCSubMode, level: lastANCLevelBySubMode[lastANCSubMode] ?? 3)
        case .normal:
            packet = .ancNormal()
        case .transparency:
            packet = lastTransparencyVocalBoost ? .transparencyVocal() : .transparency(level: lastTransparencyLevel)
        }
        begin(.anc(choice), packet)
    }

    /// Alterna o ANC seguindo o ciclo ANC -> Transparência -> Normal -> ANC usando a escrita otimista.
    /// Sem conexão, em modo somente leitura ou com escrita em andamento, não faz nada silenciosamente.
    @discardableResult
    func cycleANC() -> QCYANCChoice? {
        guard phase == .connected, !areControlsDisabled else { return nil }
        let target = ancChoice?.nextInCycle ?? .anc
        select(target)
        return target
    }

    func choose(ancSubMode target: QCYANCSubMode) {
        guard !areControlsDisabled, ancChoice == .anc, target != ancSubMode else { return }
        let level = lastANCLevelBySubMode[target] ?? 3
        begin(.ancSubMode(target), .anc(target, level: level))
    }

    /// Troca submodo e nível de uma vez (ANC automático). Só vale com o ANC ligado; mesmo submodo só muda o nível.
    func apply(ancSubMode target: QCYANCSubMode, level: UInt8) {
        guard !areControlsDisabled, ancChoice == .anc else { return }
        if target == ancSubMode {
            setANCLevel(level)
        } else {
            lastANCLevelBySubMode[target] = min(max(level, 1), 3)
            choose(ancSubMode: target)
        }
    }

    func setANCLevel(_ level: UInt8) {
        let clamped = min(max(level, 1), 3)
        guard !areControlsDisabled,
              let subMode = ancSubMode,
              subMode.hasDepthLevels,
              clamped != ancLevel else { return }
        begin(.ancLevel(clamped), .anc(subMode, level: clamped))
    }

    func setTransparencyLevel(_ level: UInt8) {
        let clamped = min(max(level, 1), 6)
        guard !areControlsDisabled, isTransparencyLevelAvailable, clamped != transparencyLevel else { return }
        begin(.transparencyLevel(clamped), .transparency(level: clamped))
    }

    func setVocalBoost(_ enabled: Bool) {
        guard !areControlsDisabled, isVocalBoostAvailable, enabled != isVocalBoostOn else { return }
        let packet: QCYPacket = enabled ? .transparencyVocal() : .transparency(level: lastTransparencyLevel)
        begin(.vocalBoost(enabled), packet)
    }

    func rememberANCScene(_ scene: QCYANScene?) {
        guard let scene else { return }
        if let subMode = scene.ancSubMode {
            lastANCSubMode = subMode
            if let level = scene.ancLevel {
                lastANCLevelBySubMode[subMode] = level
            }
        } else if scene.mode == 0x03 {
            lastTransparencyVocalBoost = scene.isTransparencyVocalEnhanced
            if let level = scene.transparencyLevel {
                lastTransparencyLevel = level
            }
        }
    }

    func resetANCMemory() {
        lastANCSubMode = .adaptive
        lastANCLevelBySubMode = [:]
        lastTransparencyVocalBoost = true
        lastTransparencyLevel = 3
    }

    // MARK: - Leitura de ANC e Transparência

    var ancChoice: QCYANCChoice? { state.ancScene.flatMap(QCYANCChoice.init(scene:)) }
    var ancSelection: QCYANCChoice? {
        if case .anc(let target)? = pending { return target }
        return ancChoice
    }
    var ancSubMode: QCYANCSubMode? {
        if case .ancSubMode(let target)? = pending { return target }
        if case .anc(.anc)? = pending { return lastANCSubMode }
        return state.ancScene?.ancSubMode
    }
    var ancLevel: UInt8? {
        if case .ancLevel(let target)? = pending { return target }
        if case .ancSubMode(let target)? = pending {
            return target.hasDepthLevels ? (lastANCLevelBySubMode[target] ?? 3) : nil
        }
        return state.ancScene?.ancLevel
    }
    var isVocalBoostAvailable: Bool { state.ancScene?.mode == 0x03 }
    var isVocalBoostOn: Bool {
        if case .vocalBoost(let enabled)? = pending { return enabled }
        return state.ancScene?.mode == 0x03 && state.ancScene?.subScene == 0x02
    }
    var isTransparencyLevelAvailable: Bool { state.ancScene?.mode == 0x03 && !isVocalBoostOn }
    var transparencyLevel: UInt8 {
        if case .transparencyLevel(let target)? = pending { return target }
        return state.ancScene?.transparencyLevel ?? lastTransparencyLevel
    }
}
