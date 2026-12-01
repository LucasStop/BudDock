import CoreAudio
import Darwin
import Foundation

/// Nome dos objetos privados criados pelo BudDock. Só o prefixo identifica o que é nosso para a limpeza de órfãos.
enum TapNaming {
    static let prefix = "BudDock-Tap-"

    static func name(bundleID: String) -> String {
        prefix + bundleID
    }

    static func isOwned(_ name: String?) -> Bool {
        name?.hasPrefix(prefix) ?? false
    }
}

enum ProbeOutcome: Equatable, Sendable {
    case granted
    case denied
    case inconclusive
}

/// Permissão "Gravação de Áudio do Sistema" não tem consulta pública: o probe decide pelo sinal que chega ao tap.
enum TapProbePolicy {
    static func evaluate(nonzeroCallbacks: UInt64, isRunningOutput: Bool) -> ProbeOutcome {
        if nonzeroCallbacks > 0 {
            return .granted
        }
        // App tocando e nenhum sinal chegou: TCC negado. App parado não prova nada.
        return isRunningOutput ? .denied : .inconclusive
    }
}

enum TapRebuildPolicy {
    /// Saída padrão diferente da que o tap usa (ou sumiu) exige recriar o aggregate.
    static func outputChanged(sessionOutputUID: String, currentOutputUID: String?) -> Bool {
        currentOutputUID != sessionOutputUID
    }
}

enum TapSessionError: Error, Equatable {
    case unsupported
    case coreAudio(OSStatus)
}

struct TapOutputDevice: Equatable, Sendable {
    let id: AudioObjectID
    let uid: String

    static func current() -> TapOutputDevice? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let unknown = AudioObjectID(kAudioObjectUnknown)
        guard let id = CoreAudioRead.value(system, kAudioHardwarePropertyDefaultOutputDevice, initial: unknown),
              id != unknown,
              let uid = CoreAudioRead.string(id, kAudioDevicePropertyDeviceUID) else {
            return nil
        }
        return TapOutputDevice(id: id, uid: uid)
    }
}

enum CoreAudioRead {
    static func value<T: BitwiseCopyable>(
        _ objectID: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        initial: T
    ) -> T? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    static func string(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfString: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &cfString) == noErr else { return nil }
        return cfString as String?
    }

    static func isRunningOutput(_ processObjectID: AudioObjectID) -> Bool {
        value(processObjectID, kAudioProcessPropertyIsRunningOutput, initial: UInt32(0)) == 1
    }
}

/// Contadores de callback escritos na thread de áudio e lidos na main. Ponteiro alinhado sem lock nem
/// `Synchronization.Atomic` (exige macOS 15; o alvo é 14.0). O probe só precisa saber se algum sinal chegou,
/// então uma leitura defasada de um ciclo basta.
final class TapSampleCounter: @unchecked Sendable {
    private let storage: UnsafeMutablePointer<UInt64>

    init() {
        storage = UnsafeMutablePointer<UInt64>.allocate(capacity: 2)
        storage.initialize(repeating: 0, count: 2)
    }

    deinit {
        storage.deinitialize(count: 2)
        storage.deallocate()
    }

    @inline(__always)
    func record(hasSignal: Bool) {
        storage[0] &+= 1
        if hasSignal {
            storage[1] &+= 1
        }
    }

    var snapshot: (callbacks: UInt64, nonzeroCallbacks: UInt64) {
        (storage[0], storage[1])
    }
}

private let stereoFrameBytes = MemoryLayout<Float>.size * 2

/// Corpo do IOProc. Roda na thread de áudio: sem alocação, lock, log ou ARC. O tap entrega o input já na taxa
/// da saída (in_frames == out_frames); se não bater por algum motivo, processa o mínimo e zera o resto.
nonisolated func renderTap(
    input: UnsafePointer<AudioBufferList>,
    output: UnsafeMutablePointer<AudioBufferList>,
    gain: AppAudioGain,
    meter: TapSampleCounter
) {
    let inputBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
    let outputBuffers = UnsafeMutableAudioBufferListPointer(output)
    guard let inBuffer = inputBuffers.first, let outBuffer = outputBuffers.first,
          let inRaw = inBuffer.mData, let outRaw = outBuffer.mData else {
        meter.record(hasSignal: false)
        for buffer in outputBuffers {
            zeroBytes(buffer, from: 0)
        }
        return
    }

    let inFrames = Int(inBuffer.mDataByteSize) / stereoFrameBytes
    let outFrames = Int(outBuffer.mDataByteSize) / stereoFrameBytes
    let frames = min(inFrames, outFrames)
    let inSamples = inRaw.assumingMemoryBound(to: Float.self)
    let outSamples = outRaw.assumingMemoryBound(to: Float.self)

    meter.record(hasSignal: containsSignal(inSamples, count: frames * 2))
    gain.process(input: inSamples, output: outSamples, frameCount: frames)

    zeroBytes(outBuffer, from: frames * stereoFrameBytes)
    for extra in outputBuffers.dropFirst() {
        zeroBytes(extra, from: 0)
    }
}

nonisolated private func containsSignal(_ samples: UnsafePointer<Float>, count: Int) -> Bool {
    for index in 0..<count where samples[index] != 0 {
        return true
    }
    return false
}

nonisolated private func zeroBytes(_ buffer: AudioBuffer, from offset: Int) {
    guard let raw = buffer.mData, Int(buffer.mDataByteSize) > offset else { return }
    _ = memset(raw + offset, 0, Int(buffer.mDataByteSize) - offset)
}

/// IOProc criado aqui e não num contexto @MainActor: a closure herdaria o isolamento e o callback de tempo real
/// dispararia SIGTRAP (checagem de executor do Swift 6 na thread do HAL).
nonisolated func makeTapIOProc(
    aggregateID: AudioObjectID,
    gain: AppAudioGain,
    meter: TapSampleCounter
) -> (OSStatus, AudioDeviceIOProcID?) {
    var ioProc: AudioDeviceIOProcID?
    let status = AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregateID, nil) { _, input, _, output, _ in
        renderTap(input: input, output: output, gain: gain, meter: meter)
    }
    return (status, ioProc)
}

/// Um tap de um app mais o aggregate privado que o entrega de volta à saída padrão.
/// Criação: tap -> aggregate -> IOProc. Destruição: stop -> IOProc -> aggregate -> tap.
/// Só é usado na main (o controlador); `start` roda fora da main porque o primeiro `AudioDeviceStart`
/// pode ficar bloqueado no diálogo de TCC.
final class ProcessTapSession {
    enum Mode: Equatable {
        /// Tap sem mudo e saída silenciosa: o app toca normal e o probe só mede se o sinal chega.
        case probe
        /// Tap com `.mutedWhenTapped`: o app só sai pelo aggregate, com o ganho do usuário.
        case active
    }

    let gain: AppAudioGain
    private let meter = TapSampleCounter()
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProc: AudioDeviceIOProcID?

    var samples: (callbacks: UInt64, nonzeroCallbacks: UInt64) {
        meter.snapshot
    }

    init(bundleID: String, processIDs: [UInt32], output: TapOutputDevice, mode: Mode, setting: AppAudioSetting) throws {
        let effective = mode == .probe ? AppAudioSetting(gain: 0, isMuted: true) : setting
        gain = AppAudioGain(gain: effective.gain, isMuted: effective.isMuted)
        do {
            try build(bundleID: bundleID, processIDs: processIDs, output: output, mode: mode)
        } catch {
            destroy()
            throw error
        }
    }

    func start() async throws {
        guard let ioProc else { throw TapSessionError.coreAudio(kAudioHardwareUnspecifiedError) }
        let aggregate = aggregateID
        let handle = IOProcHandle(value: ioProc)
        let status = await Task.detached { AudioDeviceStart(aggregate, handle.value) }.value
        guard status == noErr else { throw TapSessionError.coreAudio(status) }
    }

    /// Idempotente. Para o IOProc antes de destruir o aggregate; o app volta a tocar quando o tap sai.
    func destroy() {
        if let ioProc {
            _ = AudioDeviceStop(aggregateID, ioProc)
            _ = AudioDeviceDestroyIOProcID(aggregateID, ioProc)
            self.ioProc = nil
        }
        if aggregateID != kAudioObjectUnknown {
            _ = AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            if #available(macOS 14.2, *) {
                _ = AudioHardwareDestroyProcessTap(tapID)
            }
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    static func isRunningOutput(_ processObjectID: AudioObjectID) -> Bool {
        CoreAudioRead.isRunningOutput(processObjectID)
    }

    private func build(bundleID: String, processIDs: [UInt32], output: TapOutputDevice, mode: Mode) throws {
        guard #available(macOS 14.2, *) else { throw TapSessionError.unsupported }

        let tapUUID = UUID()
        let description = CATapDescription(stereoMixdownOfProcesses: processIDs)
        description.uuid = tapUUID
        description.name = TapNaming.name(bundleID: bundleID)
        let muteBehavior: CATapMuteBehavior = mode == .active ? .mutedWhenTapped : .unmuted
        description.muteBehavior = muteBehavior
        description.isPrivate = true

        var newTap = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(description, &newTap))
        tapID = newTap

        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: TapNaming.name(bundleID: bundleID),
            kAudioAggregateDeviceUIDKey: "com.lucasstop.BudDock.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: output.uid,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: output.uid, kAudioSubDeviceDriftCompensationKey: 1]
            ],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: tapUUID.uuidString, kAudioSubTapDriftCompensationKey: 1]
            ]
        ]
        var newAggregate = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &newAggregate))
        aggregateID = newAggregate

        let (status, proc) = makeTapIOProc(aggregateID: newAggregate, gain: gain, meter: meter)
        try check(status)
        guard let proc else { throw TapSessionError.coreAudio(kAudioHardwareUnspecifiedError) }
        ioProc = proc
    }

    private func check(_ status: OSStatus) throws {
        guard status == noErr else { throw TapSessionError.coreAudio(status) }
    }
}

/// Transporta o ponteiro do IOProc para a Task de start. Só existe para cruzar o `Sendable` de forma explícita.
private struct IOProcHandle: @unchecked Sendable {
    let value: AudioDeviceIOProcID
}
