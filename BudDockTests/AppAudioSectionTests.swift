import XCTest
@testable import BudDock

@MainActor
final class AppAudioSectionTests: XCTestCase {
    func testVisibilityRuleShowsSectionOnlyWithPlayingAppsOrDeniedPermission() {
        XCTAssertFalse(AppAudioSection.isVisible(playingCount: 0, permission: .unknown))
        XCTAssertFalse(AppAudioSection.isVisible(playingCount: 0, permission: .granted))
        XCTAssertTrue(AppAudioSection.isVisible(playingCount: 0, permission: .denied))

        XCTAssertFalse(AppAudioSection.isVisible(playingCount: -1, permission: .granted))
        XCTAssertTrue(AppAudioSection.isVisible(playingCount: -1, permission: .denied))

        XCTAssertTrue(AppAudioSection.isVisible(playingCount: 1, permission: .unknown))
        XCTAssertTrue(AppAudioSection.isVisible(playingCount: 3, permission: .granted))
        XCTAssertTrue(AppAudioSection.isVisible(playingCount: 2, permission: .denied))
    }

    func testGainPercentageClampsRoundsAndRespectsMute() {
        XCTAssertEqual(AppAudioSection.gainPercentage(for: -0.5), 0)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: 0), 0)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: 0.55), 55)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: 0.556), 56)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: 1.0), 100)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: 1.5), 150)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: 2.0), 200)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: 3.5), 200)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: .nan), 0)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: .infinity), 0)
        XCTAssertEqual(AppAudioSection.gainPercentage(for: 1.5, isMuted: true), 0)
    }

    func testFormattedPercentageMatchesExpectedDisplay() {
        XCTAssertEqual(AppAudioSection.formattedPercentage(gain: 1.0, isMuted: false), "100%")
        XCTAssertEqual(AppAudioSection.formattedPercentage(gain: 0.55, isMuted: false), "55%")
        XCTAssertEqual(AppAudioSection.formattedPercentage(gain: 1.5, isMuted: false), "150%")
        XCTAssertEqual(AppAudioSection.formattedPercentage(gain: 2.0, isMuted: false), "200%")
        XCTAssertEqual(AppAudioSection.formattedPercentage(gain: 1.5, isMuted: true), "0%")
    }

    func testIsBoostOnlyAboveOneHundredPercentWhenUnmuted() {
        XCTAssertFalse(AppAudioSection.isBoost(gain: 0, isMuted: false))
        XCTAssertFalse(AppAudioSection.isBoost(gain: 1.0, isMuted: false))
        XCTAssertFalse(AppAudioSection.isBoost(gain: 1.004, isMuted: false))
        XCTAssertTrue(AppAudioSection.isBoost(gain: 1.01, isMuted: false))
        XCTAssertTrue(AppAudioSection.isBoost(gain: 1.5, isMuted: false))
        XCTAssertTrue(AppAudioSection.isBoost(gain: 2.0, isMuted: false))
        XCTAssertFalse(AppAudioSection.isBoost(gain: 1.5, isMuted: true))
    }

    func testSnappedGainSnapsNearNeutralAndClampsBounds() {
        XCTAssertEqual(AppAudioSection.snappedGain(for: 0.99), 1.0, accuracy: 0.0001)
        XCTAssertEqual(AppAudioSection.snappedGain(for: 1.02), 1.0, accuracy: 0.0001)
        XCTAssertEqual(AppAudioSection.snappedGain(for: 0.95), 0.95, accuracy: 0.0001)
        XCTAssertEqual(AppAudioSection.snappedGain(for: 1.5), 1.5, accuracy: 0.0001)
        XCTAssertEqual(AppAudioSection.snappedGain(for: -0.3), 0.0, accuracy: 0.0001)
        XCTAssertEqual(AppAudioSection.snappedGain(for: 2.8), 2.0, accuracy: 0.0001)
        XCTAssertEqual(AppAudioSection.snappedGain(for: .nan), 0.0, accuracy: 0.0001)
    }

    func testFallbackInitialAndIgnoredSummaryFormatting() {
        XCTAssertEqual(AppAudioSection.fallbackInitial(for: "Safari"), "S")
        XCTAssertEqual(AppAudioSection.fallbackInitial(for: " música "), "M")
        XCTAssertEqual(AppAudioSection.fallbackInitial(for: "   "), "?")
        XCTAssertEqual(AppAudioSection.fallbackInitial(for: ""), "?")

        let faceTime = AppAudioApp(bundleID: "com.apple.FaceTime", name: "FaceTime", processObjectIDs: [1])
        let zoom = AppAudioApp(bundleID: "us.zoom.xos", name: "Zoom", processObjectIDs: [2])
        XCTAssertEqual(AppAudioSection.ignoredSummaryNames(for: []), "")
        XCTAssertEqual(AppAudioSection.ignoredSummaryNames(for: [faceTime]), "FaceTime")
        XCTAssertEqual(AppAudioSection.ignoredSummaryNames(for: [faceTime, zoom]), "FaceTime, Zoom")
    }

    func testAudioCaptureSettingsURLPointsToPrivacyAudioCapturePane() {
        XCTAssertEqual(
            AppAudioSection.audioCaptureSettingsURL?.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
        )
    }

    func testScrollHeightIsFixedOnlyWhenListOverflows() {
        XCTAssertNil(AppAudioSection.scrollHeight(rowCount: 0))
        XCTAssertNil(AppAudioSection.scrollHeight(rowCount: AppAudioSection.maxRowsBeforeScroll))
        XCTAssertEqual(AppAudioSection.scrollHeight(rowCount: AppAudioSection.maxRowsBeforeScroll + 1), 330)
    }
}
