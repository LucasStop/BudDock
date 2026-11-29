import AVFoundation
import XCTest
@testable import QCYBattery

final class AmbientNoiseSamplerTests: XCTestCase {
    /// Regressão: o tap do microfone roda na thread de áudio e abortava o app ao herdar `@MainActor`.
    func testTapBlockRunsOffMainActorAndMeasuresRMS() async throws {
        let accumulator = RMSAccumulator()
        let block = AVAudioEngineAmbientNoiseSampler.makeTap(accumulator)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_024))
        buffer.frameLength = 1_024
        for index in 0..<1_024 { buffer.floatChannelData![0][index] = 0.1 }
        let time = AVAudioTime(sampleTime: 0, atRate: 44_100)

        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                block(buffer, time)
                continuation.resume()
            }
        }

        XCTAssertEqual(accumulator.dBFS, -20, accuracy: 0.1)
    }

    func testSilenceReadsFloor() {
        XCTAssertEqual(RMSAccumulator().dBFS, -120)
    }
}
