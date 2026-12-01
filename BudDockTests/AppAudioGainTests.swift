import XCTest
@testable import BudDock

final class AppAudioGainTests: XCTestCase {
    private let sampleRate: Double = 48_000

    private func run(
        _ processor: AppAudioGain,
        input: [Float]
    ) -> [Float] {
        let frameCount = input.count / 2
        var output = [Float](repeating: -999, count: input.count)
        input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                guard let inPtr = inBuf.baseAddress, let outPtr = outBuf.baseAddress else { return }
                processor.process(input: inPtr, output: outPtr, frameCount: frameCount)
            }
        }
        return output
    }

    private func settle(_ processor: AppAudioGain, frames: Int = 4_000) {
        let warmup = [Float](repeating: 0.25, count: frames * 2)
        _ = run(processor, input: warmup)
    }

    func testGainOneIsBitForBitIdentityAfterSoftStart() {
        let processor = AppAudioGain(sampleRate: sampleRate, gain: 1, isMuted: false)
        settle(processor)

        let input: [Float] = [
            0.0, -0.0,
            0.1234567, -0.7654321,
            0.99999994, -1.0,
            Float.leastNormalMagnitude, -Float.leastNonzeroMagnitude,
            0.5, 0.25
        ]
        let output = run(processor, input: input)

        for idx in input.indices {
            XCTAssertEqual(output[idx].bitPattern, input[idx].bitPattern, "Divergencia na amostra \(idx)")
        }
    }

    func testGainHalfHalvesSignal() {
        let processor = AppAudioGain(sampleRate: sampleRate, gain: 0.5, isMuted: false)
        settle(processor)

        let input: [Float] = [0.8, -0.6, 0.25, -0.125, 0.5, 0.0]
        let output = run(processor, input: input)

        for idx in input.indices {
            XCTAssertEqual(output[idx], input[idx] * 0.5, accuracy: 1e-6)
        }
    }

    func testMuteProducesExactSilenceAfterRamp() {
        let processor = AppAudioGain(sampleRate: sampleRate, gain: 1, isMuted: false)
        settle(processor)

        processor.setTarget(gain: 1, muted: true)
        // Rampa de 20 ms a 48 kHz = 960 frames; 1200 frames garantem convergencia.
        let rampInput = [Float](repeating: 0.75, count: 1_200 * 2)
        let rampOutput = run(processor, input: rampInput)
        XCTAssertGreaterThan(rampOutput[0], 0)
        XCTAssertEqual(rampOutput.last, 0)

        let steadyInput: [Float] = [0.9, -0.9, 0.4, -0.4, 1.0, -1.0]
        let steadyOutput = run(processor, input: steadyInput)
        for sample in steadyOutput {
            XCTAssertEqual(sample.bitPattern, Float(0).bitPattern)
        }
    }

    func testBoostTwoLimitsHotSignalAndPreservesLowSignal() {
        let processor = AppAudioGain(sampleRate: sampleRate, gain: 2, isMuted: false)
        settle(processor)

        // Sinal forte (0.8 e -0.8): nunca ultrapassa 1.0 em modulo.
        let hotInput: [Float] = [0.8, -0.8, 0.95, -0.95, 1.0, -1.0]
        let hotOutput = run(processor, input: hotInput)
        for sample in hotOutput {
            XCTAssertLessThanOrEqual(abs(sample), 1.0)
            XCTAssertGreaterThan(abs(sample), 0.9)
        }

        // Senoide masterizada (-1.9 dBFS ~ 0.8): nenhuma amostra clipa acima de 1.0.
        let sineFrames = 512
        var sineInput = [Float](repeating: 0, count: sineFrames * 2)
        for frame in 0..<sineFrames {
            let phase = Float(frame) * 2 * .pi * 440 / Float(sampleRate)
            let value = 0.8 * sinf(phase)
            sineInput[frame * 2] = value
            sineInput[frame * 2 + 1] = -value
        }
        let sineOutput = run(processor, input: sineInput)
        for sample in sineOutput {
            XCTAssertLessThanOrEqual(abs(sample), 1.0)
        }

        // Sinal baixo (0.1 -> 0.2): nao e achatado pelo limitador.
        let lowInput: [Float] = [0.1, -0.1, 0.2, -0.2]
        let lowOutput = run(processor, input: lowInput)
        XCTAssertEqual(lowOutput[0], 0.2, accuracy: 1e-6)
        XCTAssertEqual(lowOutput[1], -0.2, accuracy: 1e-6)
        XCTAssertEqual(lowOutput[2], 0.4, accuracy: 1e-6)
        XCTAssertEqual(lowOutput[3], -0.4, accuracy: 1e-6)
    }

    func testRampNeverJumpsMoreThanOneStep() {
        let processor = AppAudioGain(sampleRate: sampleRate, gain: 1, isMuted: false)
        let frames = 2_400
        let unitInput = [Float](repeating: 1.0, count: frames * 2)

        // 1. Soft-start inicial (~40 ms): nenhum salto maior que softStartStep.
        let softStartOut = run(processor, input: unitInput)
        XCTAssertLessThanOrEqual(softStartOut[0], processor.softStartStep + 1e-6)
        for frame in 1..<frames {
            let prev = softStartOut[(frame - 1) * 2]
            let curr = softStartOut[frame * 2]
            XCTAssertGreaterThanOrEqual(curr, prev)
            XCTAssertLessThanOrEqual(curr - prev, processor.softStartStep + 1e-6)
        }
        XCTAssertEqual(softStartOut[(frames - 1) * 2], 1.0, accuracy: 1e-6)

        // 2. Transicao de mudo (~20 ms): nenhum salto maior que gainRampStep.
        processor.setTarget(gain: 1, muted: true)
        let muteOut = run(processor, input: unitInput)
        var previous: Float = 1.0
        for frame in 0..<frames {
            let curr = muteOut[frame * 2]
            XCTAssertLessThanOrEqual(curr, previous)
            XCTAssertLessThanOrEqual(previous - curr, processor.gainRampStep + 1e-6)
            previous = curr
        }
        XCTAssertEqual(muteOut[(frames - 1) * 2], 0)
    }

    func testSoftStartRearmsAfterSilenceAndIgnoresShortPause() {
        let processor = AppAudioGain(sampleRate: sampleRate, gain: 1, isMuted: false)
        settle(processor)

        // Pausa curta (100 ms < 200 ms): nao rearma soft-start.
        let shortSilence = [Float](repeating: 0, count: 4_800 * 2)
        _ = run(processor, input: shortSilence)
        let afterShort = run(processor, input: [0.5, 0.5])
        XCTAssertEqual(afterShort[0], 0.5, accuracy: 1e-6)

        // Pausa longa (220 ms > 200 ms): rearma soft-start.
        let longSilence = [Float](repeating: 0, count: 10_560 * 2)
        _ = run(processor, input: longSilence)
        let afterLong = run(processor, input: [1.0, 1.0])
        XCTAssertLessThanOrEqual(afterLong[0], processor.softStartStep + 1e-6)
        XCTAssertGreaterThan(afterLong[0], 0)
    }

    func testDifferentBufferSizesProduceConsistentOutput() {
        let totalFrames = 3_000
        var fullInput = [Float](repeating: 0, count: totalFrames * 2)
        for frame in 0..<totalFrames {
            let phase = Float(frame) * 0.05
            fullInput[frame * 2] = 0.6 * sinf(phase)
            fullInput[frame * 2 + 1] = 0.6 * cosf(phase)
        }

        let single = AppAudioGain(sampleRate: sampleRate, gain: 1.5, isMuted: false)
        let singleOutput = run(single, input: fullInput)

        let chunked = AppAudioGain(sampleRate: sampleRate, gain: 1.5, isMuted: false)
        let chunkSizes = [0, 1, 7, 64, 128, 256, 512, 1_024, 333, 675]
        var chunkedOutput: [Float] = []
        chunkedOutput.reserveCapacity(fullInput.count)

        var offsetFrames = 0
        for size in chunkSizes {
            let count = min(size, totalFrames - offsetFrames)
            let start = offsetFrames * 2
            let end = (offsetFrames + count) * 2
            if count == 0 {
                fullInput.withUnsafeBufferPointer { inBuf in
                    var dummy: Float = 0
                    if let inPtr = inBuf.baseAddress {
                        chunked.process(input: inPtr, output: &dummy, frameCount: 0)
                    }
                }
            } else {
                let slice = Array(fullInput[start..<end])
                chunkedOutput.append(contentsOf: run(chunked, input: slice))
            }
            offsetFrames += count
        }

        XCTAssertEqual(offsetFrames, totalFrames)
        XCTAssertEqual(chunkedOutput.count, singleOutput.count)
        for idx in singleOutput.indices {
            XCTAssertEqual(chunkedOutput[idx], singleOutput[idx], accuracy: 1e-6)
        }
    }

    func testNonFiniteInputDoesNotPropagate() {
        for targetGain: Float in [0.0, 0.5, 1.0, 2.0] {
            let processor = AppAudioGain(sampleRate: sampleRate, gain: targetGain, isMuted: false)
            settle(processor)

            let input: [Float] = [
                .nan, .infinity,
                -.infinity, .signalingNaN,
                0.25, -0.25
            ]
            let output = run(processor, input: input)
            for sample in output {
                XCTAssertTrue(sample.isFinite, "Amostra nao finita com gain=\(targetGain)")
            }
            XCTAssertEqual(output[0], 0)
            XCTAssertEqual(output[1], 0)
            XCTAssertEqual(output[2], 0)
            XCTAssertEqual(output[3], 0)
        }
    }

    func testInPlaceProcessingMatchesOutOfPlace() {
        let input: [Float] = [0.2, -0.4, 0.8, -0.8, 0.1, -0.1]

        let outOfPlace = AppAudioGain(sampleRate: sampleRate, gain: 1.5, isMuted: false)
        settle(outOfPlace)
        let expected = run(outOfPlace, input: input)

        let inPlace = AppAudioGain(sampleRate: sampleRate, gain: 1.5, isMuted: false)
        settle(inPlace)
        var buffer = input
        buffer.withUnsafeMutableBufferPointer { ptr in
            guard let base = ptr.baseAddress else { return }
            inPlace.process(input: base, output: base, frameCount: input.count / 2)
        }

        XCTAssertEqual(buffer, expected)
    }

    func testSetTargetClampsOutOfRangeAndNaN() {
        let processor = AppAudioGain(sampleRate: sampleRate, gain: 1, isMuted: false)

        processor.setTarget(gain: 5, muted: false)
        XCTAssertEqual(processor.targetGain, AppAudioSetting.maxGain)

        processor.setTarget(gain: -2, muted: false)
        XCTAssertEqual(processor.targetGain, 0)

        processor.setTarget(gain: .nan, muted: false)
        XCTAssertEqual(processor.targetGain, 0)

        processor.setTarget(AppAudioSetting(gain: 1.25, isMuted: false))
        XCTAssertEqual(processor.targetGain, 1.25)

        processor.setTarget(AppAudioSetting(gain: 1.25, isMuted: true))
        XCTAssertEqual(processor.targetGain, 0)
    }

    func testSampleRateScalesRampSteps() {
        let lowRate = AppAudioGain(sampleRate: 44_100)
        let highRate = AppAudioGain(sampleRate: 96_000)
        XCTAssertGreaterThan(lowRate.softStartStep, highRate.softStartStep)
        XCTAssertGreaterThan(lowRate.gainRampStep, highRate.gainRampStep)
        XCTAssertLessThan(lowRate.silenceRearmFrames, highRate.silenceRearmFrames)
    }
}
