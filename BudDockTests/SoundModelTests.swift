import CoreAudio
import XCTest
@testable import BudDock

struct VolumeWrite: Equatable, Sendable {
    let id: UInt32
    let volume: Float
}

struct MuteWrite: Equatable, Sendable {
    let id: UInt32
    let muted: Bool
}

/// Controlador falso: grava escritas do modelo e permite simular mudanças externas do sistema.
final class FakeAudioOutputs: AudioOutputControlling, @unchecked Sendable {
    private let lock = NSLock()
    var availableOutputs: [AudioOutput]
    var currentDefaultID: UInt32?
    var volumes: [UInt32: Float]
    var mutes: [UInt32: Bool]
    var setVolumeError: (any Error)?
    var setMutedError: (any Error)?
    var setDefaultError: (any Error)?

    private(set) var outputsReadCount = 0
    private(set) var startObservingCount = 0
    private(set) var stopObservingCount = 0
    private(set) var volumeWrites: [VolumeWrite] = []
    private(set) var muteWrites: [MuteWrite] = []
    private(set) var defaultWrites: [UInt32] = []
    private var changeHandler: (@Sendable () -> Void)?

    init(
        outputs: [AudioOutput] = [],
        defaultID: UInt32? = nil,
        volumes: [UInt32: Float] = [:],
        mutes: [UInt32: Bool] = [:]
    ) {
        self.availableOutputs = outputs
        self.currentDefaultID = defaultID
        self.volumes = volumes
        self.mutes = mutes
    }

    func outputs() -> [AudioOutput] {
        lock.withLock {
            outputsReadCount += 1
            return availableOutputs
        }
    }

    func defaultOutputID() -> UInt32? {
        lock.withLock { currentDefaultID }
    }

    func setDefaultOutput(_ id: UInt32) throws {
        try lock.withLock {
            defaultWrites.append(id)
            if let error = setDefaultError { throw error }
        }
    }

    func volume(of id: UInt32) -> Float? {
        lock.withLock { volumes[id] }
    }

    func setVolume(_ volume: Float, of id: UInt32) throws {
        try lock.withLock {
            volumeWrites.append(VolumeWrite(id: id, volume: volume))
            if let error = setVolumeError { throw error }
            volumes[id] = volume
        }
    }

    func isMuted(_ id: UInt32) -> Bool? {
        lock.withLock { mutes[id] }
    }

    func setMuted(_ muted: Bool, of id: UInt32) throws {
        try lock.withLock {
            muteWrites.append(MuteWrite(id: id, muted: muted))
            if let error = setMutedError { throw error }
            mutes[id] = muted
        }
    }

    func startObserving(_ onChange: @escaping @Sendable () -> Void) {
        lock.withLock {
            startObservingCount += 1
            changeHandler = onChange
        }
    }

    func stopObserving() {
        lock.withLock {
            stopObservingCount += 1
            changeHandler = nil
        }
    }

    func emitChange() {
        let handler = lock.withLock { changeHandler }
        handler?()
    }
}

@MainActor
final class SoundModelTests: XCTestCase {
    private let speakers = AudioOutput(id: 10, name: "Built-in", transport: .builtIn, canSetVolume: true)
    private let earbuds = AudioOutput(id: 20, name: "Bluetooth", transport: .bluetooth, canSetVolume: true)
    private let display = AudioOutput(id: 30, name: "HDMI", transport: .hdmi, canSetVolume: false)

    private func makeStartedModel() -> (SoundModel, FakeAudioOutputs) {
        let controller = FakeAudioOutputs(
            outputs: [speakers, earbuds, display],
            defaultID: speakers.id,
            volumes: [speakers.id: 0.5, earbuds.id: 0.8],
            mutes: [speakers.id: false, earbuds.id: true]
        )
        let model = SoundModel(controller: controller)
        model.start()
        return (model, controller)
    }

    private func flush() async {
        try? await Task.sleep(for: .milliseconds(30))
    }

    func testInertBeforeStart() {
        let controller = FakeAudioOutputs(
            outputs: [speakers, earbuds],
            defaultID: speakers.id,
            volumes: [speakers.id: 0.5],
            mutes: [speakers.id: false]
        )
        let model = SoundModel(controller: controller)

        XCTAssertTrue(model.outputs.isEmpty)
        XCTAssertNil(model.defaultOutputID)
        XCTAssertEqual(model.volume, 0)
        XCTAssertFalse(model.isMuted)
        XCTAssertFalse(model.canSetVolume)
        XCTAssertEqual(controller.outputsReadCount, 0)
        XCTAssertEqual(controller.startObservingCount, 0)

        model.setVolume(0.7)
        model.toggleMute()
        model.select(earbuds)
        XCTAssertTrue(controller.volumeWrites.isEmpty)
        XCTAssertTrue(controller.muteWrites.isEmpty)
        XCTAssertTrue(controller.defaultWrites.isEmpty)
    }

    func testSetVolumeClampsBoundsAndWritesToDefaultOutput() {
        let (model, controller) = makeStartedModel()
        XCTAssertEqual(model.volume, 0.5, accuracy: 0.001)
        XCTAssertTrue(model.canSetVolume)

        model.setVolume(-0.5)
        XCTAssertEqual(model.volume, 0)

        model.setVolume(1.5)
        XCTAssertEqual(model.volume, 1)

        model.setVolume(0.35)
        XCTAssertEqual(model.volume, 0.35, accuracy: 0.001)

        model.setVolume(.nan)
        XCTAssertEqual(model.volume, 0.35, accuracy: 0.001)

        XCTAssertEqual(controller.volumeWrites, [
            VolumeWrite(id: speakers.id, volume: 0),
            VolumeWrite(id: speakers.id, volume: 1),
            VolumeWrite(id: speakers.id, volume: 0.35)
        ])
    }

    func testSelectCallsSetDefaultOutputAndFollowsSystemEcho() async {
        let (model, controller) = makeStartedModel()

        model.select(speakers)
        XCTAssertTrue(controller.defaultWrites.isEmpty)

        model.select(earbuds)
        XCTAssertEqual(controller.defaultWrites, [earbuds.id])
        XCTAssertEqual(model.defaultOutputID, speakers.id)

        controller.currentDefaultID = earbuds.id
        controller.emitChange()
        await flush()

        XCTAssertEqual(model.defaultOutputID, earbuds.id)
        XCTAssertEqual(model.volume, 0.8, accuracy: 0.001)
        XCTAssertTrue(model.isMuted)
        XCTAssertTrue(model.canSetVolume)
    }

    func testOutputWithoutVolumeControlDisablesAndNeverWrites() {
        let controller = FakeAudioOutputs(
            outputs: [display],
            defaultID: display.id,
            volumes: [:],
            mutes: [display.id: false]
        )
        let model = SoundModel(controller: controller)
        model.start()

        XCTAssertFalse(model.canSetVolume)
        XCTAssertEqual(model.volume, 0)

        model.setVolume(0.6)
        XCTAssertTrue(controller.volumeWrites.isEmpty)
        XCTAssertEqual(model.volume, 0)
    }

    func testExternalChangesUpdateModelWithoutEchoWriteLoop() async {
        let (model, controller) = makeStartedModel()

        controller.volumes[speakers.id] = 0.25
        controller.mutes[speakers.id] = true
        controller.emitChange()
        await flush()

        XCTAssertEqual(model.volume, 0.25, accuracy: 0.001)
        XCTAssertTrue(model.isMuted)

        controller.availableOutputs = [earbuds, display]
        controller.currentDefaultID = display.id
        controller.emitChange()
        await flush()

        XCTAssertEqual(model.outputs, [earbuds, display])
        XCTAssertEqual(model.defaultOutputID, display.id)
        XCTAssertFalse(model.canSetVolume)
        XCTAssertEqual(model.volume, 0)
        XCTAssertTrue(controller.volumeWrites.isEmpty)
        XCTAssertTrue(controller.muteWrites.isEmpty)
        XCTAssertTrue(controller.defaultWrites.isEmpty)
    }

    func testToggleMuteWritesToDefaultOutput() {
        let (model, controller) = makeStartedModel()
        XCTAssertFalse(model.isMuted)

        model.toggleMute()
        XCTAssertTrue(model.isMuted)

        model.toggleMute()
        XCTAssertFalse(model.isMuted)

        XCTAssertEqual(controller.muteWrites, [
            MuteWrite(id: speakers.id, muted: true),
            MuteWrite(id: speakers.id, muted: false)
        ])
    }

    func testWriteFailuresRevertToSystemValues() {
        let (model, controller) = makeStartedModel()
        controller.setVolumeError = AudioOutputError.coreAudio(-1)
        controller.setMutedError = AudioOutputError.unsupported
        controller.setDefaultError = AudioOutputError.coreAudio(-2)

        model.setVolume(0.9)
        XCTAssertEqual(model.volume, 0.5, accuracy: 0.001)

        model.toggleMute()
        XCTAssertFalse(model.isMuted)

        model.select(earbuds)
        XCTAssertEqual(model.defaultOutputID, speakers.id)
    }

    func testStopDetachesObserverAndIgnoresSubsequentEvents() async {
        let (model, controller) = makeStartedModel()
        model.start()
        XCTAssertEqual(controller.startObservingCount, 1)

        model.stop()
        model.stop()
        XCTAssertEqual(controller.stopObservingCount, 1)

        controller.volumes[speakers.id] = 0.9
        controller.emitChange()
        await flush()
        XCTAssertEqual(model.volume, 0.5, accuracy: 0.001)

        model.setVolume(0.2)
        model.toggleMute()
        model.select(earbuds)
        XCTAssertTrue(controller.volumeWrites.isEmpty)
        XCTAssertTrue(controller.muteWrites.isEmpty)
        XCTAssertTrue(controller.defaultWrites.isEmpty)
    }

    func testDefaultOutputNameFollowsDefaultOutput() async {
        let controller = FakeAudioOutputs(
            outputs: [speakers, earbuds],
            defaultID: speakers.id,
            volumes: [speakers.id: 0.5],
            mutes: [speakers.id: false]
        )
        let model = SoundModel(controller: controller)
        XCTAssertNil(model.defaultOutputName)

        model.start()
        XCTAssertEqual(model.defaultOutputName, "Built-in")

        controller.currentDefaultID = earbuds.id
        controller.emitChange()
        await flush()
        XCTAssertEqual(model.defaultOutputName, "Bluetooth")

        controller.currentDefaultID = nil
        controller.emitChange()
        await flush()
        XCTAssertNil(model.defaultOutputName)
    }
}

final class AudioOutputsTests: XCTestCase {
    func testTransportMappingFromCoreAudioConstants() {
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeBuiltIn), .builtIn)
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeBluetooth), .bluetooth)
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeBluetoothLE), .bluetooth)
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeDisplayPort), .displayPort)
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeHDMI), .hdmi)
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeAirPlay), .airPlay)
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeUSB), .usb)
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeVirtual), .other)
        XCTAssertEqual(AudioOutput.Transport(coreAudioTransport: kAudioDeviceTransportTypeUnknown), .other)
    }

    private struct ListenerBlockBox: @unchecked Sendable {
        let block: AudioObjectPropertyListenerBlock
    }

    /// Regressão: callbacks do CoreAudio rodam fora da main e não podem herdar `@MainActor`.
    func testCoreAudioListenerBlockAndModelNotificationRunOffMainActor() async {
        let expectation = expectation(description: "listener block invoked off main")
        let box = await MainActor.run {
            ListenerBlockBox(block: SystemAudioOutputs.makeListenerBlock {
                expectation.fulfill()
            })
        }

        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                var address = AudioObjectPropertyAddress(
                    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                withUnsafePointer(to: &address) { pointer in
                    box.block(1, pointer)
                }
                continuation.resume()
            }
        }
        await fulfillment(of: [expectation], timeout: 1)

        let speakers = AudioOutput(id: 1, name: "Built-in", transport: .builtIn, canSetVolume: true)
        let controller = FakeAudioOutputs(outputs: [speakers], defaultID: 1, volumes: [1: 0.4], mutes: [1: false])
        let model = await MainActor.run {
            let instance = SoundModel(controller: controller)
            instance.start()
            return instance
        }

        controller.volumes[1] = 0.75
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                controller.emitChange()
                continuation.resume()
            }
        }
        try? await Task.sleep(for: .milliseconds(30))

        let observedVolume = await MainActor.run { model.volume }
        XCTAssertEqual(observedVolume, 0.75, accuracy: 0.001)
    }
}
