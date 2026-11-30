import AVFoundation
import Foundation

enum AmbientNoiseError: Error, Equatable {
    case denied
    case unavailable
}

/// Mede o nível de ruído ambiente em dBFS durante uma janela curta, atrás de protocolo para testes.
@MainActor
protocol AmbientNoiseSampling: AnyObject {
    func sampleLevel(duration: Duration) async throws -> Float
}

/// Implementação nula (previews e coordenador inerte).
@MainActor
final class NoOpAmbientNoiseSampler: AmbientNoiseSampling {
    func sampleLevel(duration: Duration) async throws -> Float { throw AmbientNoiseError.unavailable }
}

/// Soma de quadrados acumulada na thread de áudio; só RMS fica guardado, nenhum buffer é mantido nem gravado.
final class RMSAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var sum: Double = 0
    private var count: Int = 0

    func add(_ samples: UnsafeBufferPointer<Float>) {
        var local: Double = 0
        for sample in samples { local += Double(sample * sample) }
        lock.lock()
        sum += local
        count += samples.count
        lock.unlock()
    }

    var dBFS: Float {
        lock.lock()
        defer { lock.unlock() }
        guard count > 0, sum > 0 else { return -120 }
        return max(-120, Float(10 * log10(sum / Double(count))))
    }
}

/// Liga o microfone padrão do Mac só durante `duration` e devolve o RMS em dBFS. Pede permissão na primeira vez.
@MainActor
final class AVAudioEngineAmbientNoiseSampler: AmbientNoiseSampling {
    func sampleLevel(duration: Duration) async throws -> Float {
        try await ensureAuthorized()

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AmbientNoiseError.unavailable }

        let accumulator = RMSAccumulator()
        input.installTap(onBus: 0, bufferSize: 4096, format: format, block: Self.makeTap(accumulator))
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw AmbientNoiseError.unavailable
        }
        defer {
            input.removeTap(onBus: 0)
            engine.stop()
        }
        try await Task.sleep(for: duration)
        return accumulator.dBFS
    }

    /// O bloco do tap roda na thread de áudio: criado em contexto `nonisolated` para não herdar o `@MainActor`
    /// da classe (o Swift 6 aborta o app ao checar o isolamento fora da main).
    nonisolated static func makeTap(_ accumulator: RMSAccumulator) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            accumulator.add(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
    }

    private func ensureAuthorized() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw AmbientNoiseError.denied }
        default: throw AmbientNoiseError.denied
        }
    }
}
