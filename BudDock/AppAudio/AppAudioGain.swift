import Darwin

/// Processador de ganho estéreo (Float32 interleaved) livre de CoreAudio e seguro para thread de áudio:
/// sem alocação, sem lock, sem log e sem ARC no caminho quente (`process`).
final class AppAudioGain: @unchecked Sendable {
    static let maxGain: Float = AppAudioSetting.maxGain
    static let defaultSampleRate: Double = 48_000
    static let softStartDuration: Double = 0.040
    static let silenceRearmDuration: Double = 0.200
    static let gainRampDuration: Double = 0.020
    static let limiterThreshold: Float = 0.9
    static let silenceThreshold: Float = 1e-6

    let sampleRate: Double
    let gainRampStep: Float
    let softStartStep: Float
    let silenceRearmFrames: Int

    // Alvo único em Float32 alinhado: escrito fora da thread de áudio e lido em `process` sem lock nem ARC.
    // `Synchronization.Atomic` exige macOS 15+, enquanto o alvo do app é macOS 14.0.
    private let targetGainStorage: UnsafeMutablePointer<Float>
    private var currentGain: Float
    private var softStartGain: Float = 0
    private var silentFrames: Int = 0

    init(
        sampleRate: Double = AppAudioGain.defaultSampleRate,
        gain: Float = 1,
        isMuted: Bool = false
    ) {
        let validRate = (sampleRate.isFinite && sampleRate > 0) ? sampleRate : Self.defaultSampleRate
        self.sampleRate = validRate
        self.gainRampStep = Float(1.0 / max(1.0, validRate * Self.gainRampDuration))
        self.softStartStep = Float(1.0 / max(1.0, validRate * Self.softStartDuration))
        self.silenceRearmFrames = max(1, Int((validRate * Self.silenceRearmDuration).rounded()))

        let initialTarget = Self.effectiveGain(gain: gain, isMuted: isMuted)
        self.currentGain = initialTarget
        self.targetGainStorage = UnsafeMutablePointer<Float>.allocate(capacity: 1)
        self.targetGainStorage.initialize(to: initialTarget)
    }

    deinit {
        targetGainStorage.deinitialize(count: 1)
        targetGainStorage.deallocate()
    }

    var targetGain: Float {
        targetGainStorage.pointee
    }

    func setTarget(gain: Float, muted: Bool) {
        targetGainStorage.pointee = Self.effectiveGain(gain: gain, isMuted: muted)
    }

    func setTarget(_ setting: AppAudioSetting) {
        setTarget(gain: setting.gain, muted: setting.isMuted)
    }

    func process(
        input: UnsafePointer<Float>,
        output: UnsafeMutablePointer<Float>,
        frameCount: Int
    ) {
        guard frameCount > 0 else { return }

        let target = targetGainStorage.pointee
        var gain = currentGain
        var softStart = softStartGain
        var quietFrames = silentFrames

        for frame in 0..<frameCount {
            let index = frame &* 2
            let left: Float = input[index].isFinite ? input[index] : 0
            let right: Float = input[index &+ 1].isFinite ? input[index &+ 1] : 0

            let isSilent = abs(left) <= Self.silenceThreshold && abs(right) <= Self.silenceThreshold
            gain = Self.step(from: gain, toward: target, maxStep: gainRampStep)
            updateSoftStart(isSilent: isSilent, softStart: &softStart, silentFrames: &quietFrames)
            Self.writeStereo(
                left: left,
                right: right,
                effectiveGain: gain * softStart,
                output: output,
                index: index
            )
        }

        currentGain = gain
        softStartGain = softStart
        silentFrames = quietFrames
    }

    @inline(__always)
    private static func writeStereo(
        left: Float,
        right: Float,
        effectiveGain: Float,
        output: UnsafeMutablePointer<Float>,
        index: Int
    ) {
        if effectiveGain == 0 {
            output[index] = 0
            output[index &+ 1] = 0
        } else if effectiveGain == 1 {
            output[index] = left
            output[index &+ 1] = right
        } else if effectiveGain < 1 {
            output[index] = left * effectiveGain
            output[index &+ 1] = right * effectiveGain
        } else {
            output[index] = softLimit(left * effectiveGain)
            output[index &+ 1] = softLimit(right * effectiveGain)
        }
    }

    private static func effectiveGain(gain: Float, isMuted: Bool) -> Float {
        guard !isMuted, gain.isFinite else { return 0 }
        return min(max(gain, 0), maxGain)
    }

    @inline(__always)
    private static func step(from current: Float, toward target: Float, maxStep: Float) -> Float {
        let delta = target - current
        if abs(delta) <= maxStep {
            return target
        }
        return delta > 0 ? current + maxStep : current - maxStep
    }

    @inline(__always)
    private func updateSoftStart(
        isSilent: Bool,
        softStart: inout Float,
        silentFrames: inout Int
    ) {
        if isSilent {
            if silentFrames < silenceRearmFrames {
                silentFrames &+= 1
            }
            if silentFrames >= silenceRearmFrames {
                softStart = 0
            }
        } else {
            silentFrames = 0
            if softStart < 1 {
                softStart = min(1, softStart + softStartStep)
            }
        }
    }

    @inline(__always)
    private static func softLimit(_ sample: Float) -> Float {
        let magnitude = abs(sample)
        guard magnitude > limiterThreshold else { return sample }
        let headroom: Float = 1 - limiterThreshold
        let excess = (magnitude - limiterThreshold) / headroom
        let limited = min(1, limiterThreshold + headroom * tanhf(excess))
        return sample < 0 ? -limited : limited
    }
}
