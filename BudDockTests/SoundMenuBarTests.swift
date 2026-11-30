import AppKit
import XCTest
@testable import BudDock

@MainActor
final class SoundMenuBarTests: XCTestCase {
    func testSpeakerSymbolNameCoversMutedZeroBandsBoundsAndNoVolumeControl() {
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 0.7, isMuted: true), "speaker.slash")
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 0, isMuted: true), "speaker.slash")
        XCTAssertEqual(
            MenuBarSpeakerIcon.speakerSymbolName(volume: 0, isMuted: true, canSetVolume: false),
            "speaker.slash"
        )
        XCTAssertEqual(
            MenuBarSpeakerIcon.speakerSymbolName(volume: 0, isMuted: false, canSetVolume: false),
            "speaker.wave.2"
        )

        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 0, isMuted: false), "speaker.slash")
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: -0.2, isMuted: false), "speaker.slash")
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: .nan, isMuted: false), "speaker.slash")

        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 0.01, isMuted: false), "speaker.wave.1")
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 1.0 / 3.0, isMuted: false), "speaker.wave.1")

        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 0.34, isMuted: false), "speaker.wave.2")
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 0.5, isMuted: false), "speaker.wave.2")
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 2.0 / 3.0, isMuted: false), "speaker.wave.2")

        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 0.67, isMuted: false), "speaker.wave.3")
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 1.0, isMuted: false), "speaker.wave.3")
        XCTAssertEqual(MenuBarSpeakerIcon.speakerSymbolName(volume: 1.5, isMuted: false), "speaker.wave.3")
    }

    func testTransportSymbolNamesMatchPrototypeAndExistInSystem() {
        let expected: [(AudioOutput.Transport, String)] = [
            (.builtIn, "laptopcomputer"),
            (.bluetooth, "headphones"),
            (.displayPort, "display"),
            (.hdmi, "display"),
            (.airPlay, "airplayaudio"),
            (.usb, "cable.connector"),
            (.other, "speaker.wave.2")
        ]

        for (transport, symbol) in expected {
            let resolved = QCYSoundSection.transportSymbolName(for: transport)
            XCTAssertEqual(resolved, symbol)
            XCTAssertNotNil(NSImage(systemSymbolName: resolved, accessibilityDescription: nil))
        }

        for speaker in ["speaker.slash", "speaker.wave.1", "speaker.wave.2", "speaker.wave.3"] {
            XCTAssertNotNil(NSImage(systemSymbolName: speaker, accessibilityDescription: nil))
        }
    }

    func testVolumePercentageClampsAndRounds() {
        XCTAssertEqual(QCYSoundSection.volumePercentage(for: -0.5), 0)
        XCTAssertEqual(QCYSoundSection.volumePercentage(for: 0), 0)
        XCTAssertEqual(QCYSoundSection.volumePercentage(for: 0.72), 72)
        XCTAssertEqual(QCYSoundSection.volumePercentage(for: 0.726), 73)
        XCTAssertEqual(QCYSoundSection.volumePercentage(for: 1), 100)
        XCTAssertEqual(QCYSoundSection.volumePercentage(for: 1.4), 100)
        XCTAssertEqual(QCYSoundSection.volumePercentage(for: .nan), 0)
    }

    func testOutputListScrollsStartingAtSixItems() {
        XCTAssertFalse(QCYSoundSection.usesScrollContainer(outputCount: 0))
        XCTAssertFalse(QCYSoundSection.usesScrollContainer(outputCount: 5))
        XCTAssertTrue(QCYSoundSection.usesScrollContainer(outputCount: 6))
        XCTAssertTrue(QCYSoundSection.usesScrollContainer(outputCount: 9))
    }

    func testPopoverShowsHeadphonesSectionOnlyWhenConnected() {
        XCTAssertTrue(QCYMenuBarPopover.showsHeadphonesSection(connectedCount: 1))
        XCTAssertTrue(QCYMenuBarPopover.showsHeadphonesSection(connectedCount: 3))
        XCTAssertFalse(QCYMenuBarPopover.showsHeadphonesSection(connectedCount: 0))
    }

    func testRingKindsKeepLeftAndRightWhenASideHasNoReading() {
        let left = BatteryComponent(kind: .left, percent: 80, isCharging: false)
        let single = BatteryComponent(kind: .single, percent: 60, isCharging: false)
        XCTAssertEqual(QCYMenuBarPopover.ringKinds(for: [left]), [.left, .right])
        XCTAssertEqual(QCYMenuBarPopover.ringKinds(for: []), [.left, .right])
        XCTAssertEqual(QCYMenuBarPopover.ringKinds(for: [single]), [.single])
    }

    func testIsPlayingOnBluetoothFollowsDefaultOutput() async {
        let speakers = AudioOutput(id: 1, name: "Built-in", transport: .builtIn, canSetVolume: true)
        let buds = AudioOutput(id: 2, name: "Buds", transport: .bluetooth, canSetVolume: true)
        let controller = FakeAudioOutputs(outputs: [speakers, buds], defaultID: buds.id, volumes: [1: 0.5, 2: 0.5])
        let model = SoundModel(controller: controller)
        model.start()
        XCTAssertTrue(model.isPlayingOnBluetooth)

        controller.currentDefaultID = speakers.id
        controller.emitChange()
        await Task.yield()
        await Task.yield()
        XCTAssertFalse(model.isPlayingOnBluetooth)
    }

    func testMuteProgressAnimatesToMutedAndBack() async throws {
        let speakers = AudioOutput(id: 1, name: "Built-in", transport: .builtIn, canSetVolume: true)
        let controller = FakeAudioOutputs(outputs: [speakers], defaultID: 1, volumes: [1: 0.5], mutes: [1: false])
        let model = SoundModel(controller: controller)
        model.start()
        XCTAssertEqual(model.muteProgress, 0)

        model.toggleMute()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(model.muteProgress, 1, accuracy: 0.001)

        model.toggleMute()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(model.muteProgress, 0, accuracy: 0.001)
    }

    func testSpeakerSymbolFollowsSoundModelTransitionsThroughFakeController() async {
        let speakers = AudioOutput(id: 1, name: "Built-in", transport: .builtIn, canSetVolume: true)
        let display = AudioOutput(id: 2, name: "HDMI", transport: .hdmi, canSetVolume: false)
        let controller = FakeAudioOutputs(
            outputs: [speakers, display],
            defaultID: speakers.id,
            volumes: [speakers.id: 0.8],
            mutes: [speakers.id: false, display.id: false]
        )
        let model = SoundModel(controller: controller)
        model.start()

        XCTAssertEqual(
            MenuBarSpeakerIcon.speakerSymbolName(
                volume: model.volume,
                isMuted: model.isMuted,
                canSetVolume: model.canSetVolume
            ),
            "speaker.wave.3"
        )

        model.toggleMute()
        XCTAssertEqual(
            MenuBarSpeakerIcon.speakerSymbolName(
                volume: model.volume,
                isMuted: model.isMuted,
                canSetVolume: model.canSetVolume
            ),
            "speaker.slash"
        )

        model.toggleMute()
        model.setVolume(0.2)
        XCTAssertEqual(
            MenuBarSpeakerIcon.speakerSymbolName(
                volume: model.volume,
                isMuted: model.isMuted,
                canSetVolume: model.canSetVolume
            ),
            "speaker.wave.1"
        )

        controller.currentDefaultID = display.id
        controller.emitChange()
        try? await Task.sleep(for: .milliseconds(30))

        XCTAssertFalse(model.canSetVolume)
        XCTAssertEqual(
            MenuBarSpeakerIcon.speakerSymbolName(
                volume: model.volume,
                isMuted: model.isMuted,
                canSetVolume: model.canSetVolume
            ),
            "speaker.wave.2"
        )
    }
}
