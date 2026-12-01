import CoreAudio
import Darwin
import XCTest
@testable import BudDock

/// Lógica pura da sessão de tap: nomes, decisão do probe, quando recriar e o corpo do IOProc com buffers sintéticos.
/// Nenhum teste chama CoreAudio real nem dispara TCC.
final class AppAudioTapTests: XCTestCase {
    func testTapNamingUsesBundleIDAndOnlyOwnsItsPrefix() {
        XCTAssertEqual(TapNaming.name(bundleID: "com.apple.Music"), "BudDock-Tap-com.apple.Music")
        XCTAssertTrue(TapNaming.isOwned("BudDock-Tap-com.apple.Music"))
        XCTAssertFalse(TapNaming.isOwned("Music Aggregate"))
        XCTAssertFalse(TapNaming.isOwned("buddock-tap-lowercase"))
        XCTAssertFalse(TapNaming.isOwned(nil))
    }

    func testProbeGrantedAsSoonAsAnySampleArrives() {
        XCTAssertEqual(TapProbePolicy.evaluate(nonzeroCallbacks: 1, isRunningOutput: false), .granted)
        XCTAssertEqual(TapProbePolicy.evaluate(nonzeroCallbacks: 74, isRunningOutput: true), .granted)
    }

    func testProbeDeniedOnlyWhenAppIsPlayingAndNothingArrives() {
        XCTAssertEqual(TapProbePolicy.evaluate(nonzeroCallbacks: 0, isRunningOutput: true), .denied)
    }

    func testProbeInconclusiveWhenAppIsSilent() {
        XCTAssertEqual(TapProbePolicy.evaluate(nonzeroCallbacks: 0, isRunningOutput: false), .inconclusive)
    }

    func testOutputRebuildOnlyWhenUIDChangesOrDisappears() {
        XCTAssertFalse(TapRebuildPolicy.outputChanged(sessionOutputUID: "speakers", currentOutputUID: "speakers"))
        XCTAssertTrue(TapRebuildPolicy.outputChanged(sessionOutputUID: "speakers", currentOutputUID: "qcy"))
        XCTAssertTrue(TapRebuildPolicy.outputChanged(sessionOutputUID: "speakers", currentOutputUID: nil))
    }

    func testRenderTapZeroesOutputFramesWithoutInputAndCountsSignal() {
        let gain = AppAudioGain(gain: 1, isMuted: false)
        let meter = TapSampleCounter()
        var input = [Float](repeating: 0.5, count: 4 * 2)
        var output = [Float](repeating: 7, count: 6 * 2)

        input.withUnsafeMutableBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                withBufferList(inBuf.baseAddress!, frames: 4) { inList in
                    withBufferList(outBuf.baseAddress!, frames: 6) { outList in
                        renderTap(input: UnsafePointer(inList), output: outList, gain: gain, meter: meter)
                    }
                }
            }
        }

        XCTAssertEqual(Array(output[8..<12]), [0, 0, 0, 0], "frames sem input precisam sair zerados")
        XCTAssertEqual(meter.snapshot.callbacks, 1)
        XCTAssertEqual(meter.snapshot.nonzeroCallbacks, 1)
    }

    func testRenderTapSilentInputCountsCallbackWithoutSignal() {
        let gain = AppAudioGain(gain: 1, isMuted: false)
        let meter = TapSampleCounter()
        var input = [Float](repeating: 0, count: 4 * 2)
        var output = [Float](repeating: 0, count: 4 * 2)

        input.withUnsafeMutableBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                withBufferList(inBuf.baseAddress!, frames: 4) { inList in
                    withBufferList(outBuf.baseAddress!, frames: 4) { outList in
                        renderTap(input: UnsafePointer(inList), output: outList, gain: gain, meter: meter)
                    }
                }
            }
        }

        XCTAssertEqual(meter.snapshot.callbacks, 1)
        XCTAssertEqual(meter.snapshot.nonzeroCallbacks, 0)
    }

    private func withBufferList<R>(
        _ samples: UnsafeMutablePointer<Float>,
        frames: Int,
        _ body: (UnsafeMutablePointer<AudioBufferList>) -> R
    ) -> R {
        let list = AudioBufferList.allocate(maximumBuffers: 1)
        defer { free(list.unsafeMutablePointer) }
        list[0] = AudioBuffer(
            mNumberChannels: 2,
            mDataByteSize: UInt32(frames * MemoryLayout<Float>.size * 2),
            mData: UnsafeMutableRawPointer(samples)
        )
        return body(list.unsafeMutablePointer)
    }
}
