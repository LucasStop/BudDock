import Foundation
import Observation
import XCTest
@testable import BudDock

@MainActor
final class AppAudioModelTests: XCTestCase {
    private let safari = AppAudioApp(bundleID: "com.apple.Safari", name: "Safari", processObjectIDs: [101])
    private let music = AppAudioApp(bundleID: "com.apple.Music", name: "Música", processObjectIDs: [102])
    private let chrome = AppAudioApp(bundleID: "com.google.Chrome", name: "Chrome", processObjectIDs: [103, 104])
    private let facetime = AppAudioApp(bundleID: "com.apple.FaceTime", name: "FaceTime", processObjectIDs: [105])

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "com.lucasstop.BudDockTests.appAudio.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        try await super.tearDown()
    }

    private struct Fixture {
        let model: AppAudioModel
        let source: LocalFakeAppAudioSource
        let controller: FakeAppAudioController
    }

    private func makeFixture(
        apps: [AppAudioApp] = [],
        permission: AppAudioPermission = .granted,
        started: Bool = true
    ) -> Fixture {
        let source = LocalFakeAppAudioSource(apps: apps)
        let controller = FakeAppAudioController(permission: permission)
        let store = AppAudioStore(defaults: defaults)
        let model = AppAudioModel(source: source, controller: controller, store: store)
        if started {
            model.start()
        }
        return Fixture(model: model, source: source, controller: controller)
    }

    private func flush() async {
        try? await Task.sleep(for: .milliseconds(30))
    }

    func testInertBeforeStartAndStartCleansOrphansOnce() {
        let fixture = makeFixture(apps: [safari, facetime], started: false)

        XCTAssertTrue(fixture.model.apps.isEmpty)
        XCTAssertTrue(fixture.model.ignoredApps.isEmpty)
        XCTAssertFalse(fixture.model.isExpanded)
        XCTAssertEqual(fixture.source.activeAppsReadCount, 0)
        XCTAssertEqual(fixture.source.startObservingCount, 0)
        XCTAssertEqual(fixture.controller.cleanupOrphansCount, 0)

        fixture.model.start()
        fixture.model.start()

        XCTAssertEqual(fixture.controller.cleanupOrphansCount, 1)
        XCTAssertEqual(fixture.source.startObservingCount, 1)
        XCTAssertEqual(fixture.model.apps, [safari])
        XCTAssertEqual(fixture.model.ignoredApps, [facetime])
        XCTAssertTrue(fixture.controller.appliedCalls.isEmpty)
    }

    func testOpenAppsExcludePlayingAndIgnoredAndSortByName() {
        let spotify = AppAudioApp(bundleID: "com.spotify.client", name: "Spotify", processObjectIDs: [])
        let notion = AppAudioApp(bundleID: "notion.id", name: "notion", processObjectIDs: [])
        let zoom = AppAudioApp(bundleID: "us.zoom.xos", name: "Zoom", processObjectIDs: [])
        let safariOpen = AppAudioApp(bundleID: safari.bundleID, name: "Safari", processObjectIDs: [])
        let fixture = makeFixture(started: false)
        fixture.source.setApps([safari])
        fixture.source.setOpen([spotify, zoom, safariOpen, notion])
        fixture.model.start()

        XCTAssertEqual(fixture.model.openApps.map(\.bundleID), ["notion.id", "com.spotify.client"])
        XCTAssertEqual(fixture.model.apps.map(\.bundleID), [safari.bundleID])
    }

    func testSettingOnOpenAppIsStoredWithoutTap() {
        let spotify = AppAudioApp(bundleID: "com.spotify.client", name: "Spotify", processObjectIDs: [])
        let fixture = makeFixture(started: false)
        fixture.source.setOpen([spotify])
        fixture.model.start()

        fixture.model.setGain(0.4, for: spotify.bundleID)

        XCTAssertEqual(fixture.model.setting(for: spotify.bundleID).gain, 0.4, accuracy: 0.001)
        XCTAssertTrue(fixture.controller.appliedCalls.isEmpty)
    }

    func testSetGainClampsBoundsIgnoresNaNAndApplies() {
        let fixture = makeFixture(apps: [safari])

        fixture.model.setGain(-0.5, for: safari.bundleID)
        XCTAssertEqual(fixture.model.setting(for: safari.bundleID).gain, 0)

        fixture.model.setGain(2.8, for: safari.bundleID)
        XCTAssertEqual(fixture.model.setting(for: safari.bundleID).gain, 2)

        fixture.model.setGain(0.65, for: safari.bundleID)
        XCTAssertEqual(fixture.model.setting(for: safari.bundleID).gain, 0.65, accuracy: 0.001)

        fixture.model.setGain(.nan, for: safari.bundleID)
        XCTAssertEqual(fixture.model.setting(for: safari.bundleID).gain, 0.65, accuracy: 0.001)

        fixture.model.setGain(1.0, for: safari.bundleID)
        XCTAssertNil(fixture.model.settings[safari.bundleID])
        XCTAssertNil(fixture.controller.activeTaps[safari.bundleID])

        XCTAssertEqual(fixture.controller.appliedCalls, [
            AppAudioApplyCall(setting: AppAudioSetting(gain: 0, isMuted: false), app: safari),
            AppAudioApplyCall(setting: AppAudioSetting(gain: 2, isMuted: false), app: safari),
            AppAudioApplyCall(setting: AppAudioSetting(gain: 0.65, isMuted: false), app: safari),
            AppAudioApplyCall(setting: AppAudioSetting(gain: 1, isMuted: false), app: safari)
        ])
    }

    func testToggleMutePreservesGainAndDestroysTapWhenNeutral() {
        let fixture = makeFixture(apps: [safari, music])

        fixture.model.toggleMute(for: safari.bundleID)
        XCTAssertEqual(fixture.model.setting(for: safari.bundleID), AppAudioSetting(gain: 1, isMuted: true))
        XCTAssertEqual(fixture.controller.activeTaps[safari.bundleID], AppAudioSetting(gain: 1, isMuted: true))

        fixture.model.toggleMute(for: safari.bundleID)
        XCTAssertEqual(fixture.model.setting(for: safari.bundleID), AppAudioSetting(gain: 1, isMuted: false))
        XCTAssertNil(fixture.model.settings[safari.bundleID])
        XCTAssertNil(fixture.controller.activeTaps[safari.bundleID])

        fixture.model.setGain(0.4, for: music.bundleID)
        fixture.model.toggleMute(for: music.bundleID)
        XCTAssertEqual(fixture.model.setting(for: music.bundleID), AppAudioSetting(gain: 0.4, isMuted: true))

        fixture.model.toggleMute(for: music.bundleID)
        XCTAssertEqual(fixture.model.setting(for: music.bundleID), AppAudioSetting(gain: 0.4, isMuted: false))
        XCTAssertEqual(fixture.controller.activeTaps[music.bundleID], AppAudioSetting(gain: 0.4, isMuted: false))
    }

    func testRestoreAllResetsSettingsReleasesAllAndKeepsIgnoredAndExpanded() {
        let fixture = makeFixture(apps: [safari, music])
        fixture.model.setGain(0.5, for: safari.bundleID)
        fixture.model.toggleMute(for: music.bundleID)
        fixture.model.ignore(chrome.bundleID)
        fixture.model.toggleExpanded()

        XCTAssertTrue(fixture.model.hasCustomSettings)

        fixture.model.restoreAll()

        XCTAssertTrue(fixture.model.settings.isEmpty)
        XCTAssertFalse(fixture.model.hasCustomSettings)
        XCTAssertEqual(fixture.model.setting(for: safari.bundleID), AppAudioSetting())
        XCTAssertEqual(fixture.model.setting(for: music.bundleID), AppAudioSetting())
        XCTAssertEqual(fixture.controller.releaseAllCount, 1)
        XCTAssertTrue(fixture.controller.activeTaps.isEmpty)
        XCTAssertTrue(fixture.model.isIgnored(chrome.bundleID))
        XCTAssertTrue(fixture.model.isExpanded)
    }

    func testIgnoreReleasesTapMovesAppAndUnignoreRestoresIt() {
        let fixture = makeFixture(apps: [safari, facetime])
        XCTAssertEqual(fixture.model.apps, [safari])
        XCTAssertEqual(fixture.model.ignoredApps, [facetime])

        fixture.model.setGain(0.5, for: safari.bundleID)
        XCTAssertEqual(fixture.controller.activeTaps[safari.bundleID], AppAudioSetting(gain: 0.5, isMuted: false))

        fixture.model.ignore(safari.bundleID)
        XCTAssertEqual(fixture.controller.releasedBundleIDs, [safari.bundleID])
        XCTAssertNil(fixture.controller.activeTaps[safari.bundleID])
        XCTAssertTrue(fixture.model.apps.isEmpty)
        XCTAssertEqual(fixture.model.ignoredApps, [safari, facetime])

        fixture.model.setGain(0.2, for: safari.bundleID)
        XCTAssertNil(fixture.controller.activeTaps[safari.bundleID])

        fixture.model.unignore(safari.bundleID)
        XCTAssertEqual(fixture.model.apps, [safari])
        XCTAssertEqual(fixture.model.ignoredApps, [facetime])
        XCTAssertEqual(fixture.controller.activeTaps[safari.bundleID], AppAudioSetting(gain: 0.5, isMuted: false))
    }

    func testStoppedAppReleasesTapButReappliesSavedSettingWhenReturning() async {
        let fixture = makeFixture(apps: [safari, music])
        fixture.model.setGain(0.6, for: safari.bundleID)
        XCTAssertEqual(fixture.controller.appliedCalls.count, 1)

        // Adding another neutral app must not re-apply Safari's existing tap.
        fixture.source.setApps([safari, music, chrome])
        fixture.source.emitChange()
        await flush()
        XCTAssertEqual(fixture.controller.appliedCalls.count, 1)

        // Safari stops playing: tap is released, saved setting stays.
        fixture.source.setApps([music])
        fixture.source.emitChange()
        await flush()
        XCTAssertEqual(fixture.controller.releasedBundleIDs, [safari.bundleID])
        XCTAssertNil(fixture.controller.activeTaps[safari.bundleID])
        XCTAssertEqual(fixture.model.settings[safari.bundleID], AppAudioSetting(gain: 0.6, isMuted: false))

        // Safari starts playing again with a new audio process ID: setting is reapplied.
        let safariReborn = AppAudioApp(bundleID: safari.bundleID, name: "Safari", processObjectIDs: [209])
        fixture.source.setApps([music, safariReborn])
        fixture.source.emitChange()
        await flush()
        XCTAssertEqual(fixture.controller.appliedCalls.last, AppAudioApplyCall(
            setting: AppAudioSetting(gain: 0.6, isMuted: false),
            app: safariReborn
        ))
        XCTAssertEqual(fixture.controller.activeTaps[safari.bundleID], AppAudioSetting(gain: 0.6, isMuted: false))
    }

    func testProcessIDChangeReappliesActiveTap() async {
        let fixture = makeFixture(apps: [chrome])
        fixture.model.setGain(1.5, for: chrome.bundleID)
        XCTAssertEqual(fixture.controller.appliedCalls.count, 1)

        let chromeWithNewHelper = AppAudioApp(
            bundleID: chrome.bundleID,
            name: chrome.name,
            processObjectIDs: [103, 104, 199]
        )
        fixture.source.setApps([chromeWithNewHelper])
        fixture.source.emitChange()
        await flush()

        XCTAssertEqual(fixture.controller.appliedCalls.count, 2)
        XCTAssertEqual(fixture.controller.appliedCalls.last?.app, chromeWithNewHelper)
    }

    func testPersistenceAcrossInstancesRestoresStateAndTaps() {
        let first = makeFixture(apps: [safari, music])
        first.model.setGain(1.4, for: safari.bundleID)
        first.model.toggleMute(for: music.bundleID)
        first.model.ignore(chrome.bundleID)
        first.model.unignore(facetime.bundleID)
        first.model.setExpanded(true)

        let second = makeFixture(apps: [safari, music, facetime])
        XCTAssertTrue(second.model.isExpanded)
        XCTAssertEqual(second.model.setting(for: safari.bundleID), AppAudioSetting(gain: 1.4, isMuted: false))
        XCTAssertEqual(second.model.setting(for: music.bundleID), AppAudioSetting(gain: 1, isMuted: true))
        XCTAssertTrue(second.model.isIgnored(chrome.bundleID))
        XCTAssertFalse(second.model.isIgnored(facetime.bundleID))
        XCTAssertEqual(second.controller.activeTaps[safari.bundleID], AppAudioSetting(gain: 1.4, isMuted: false))
        XCTAssertEqual(second.controller.activeTaps[music.bundleID], AppAudioSetting(gain: 1, isMuted: true))
    }

    func testPermissionDeniedIsReflectedSynchronouslyAndAsynchronously() {
        let fixture = makeFixture(apps: [safari], permission: .unknown)
        XCTAssertEqual(fixture.model.permission, .unknown)

        fixture.controller.permissionOnApply = .denied
        fixture.model.setGain(0.5, for: safari.bundleID)
        XCTAssertEqual(fixture.model.permission, .denied)
        XCTAssertNil(fixture.controller.activeTaps[safari.bundleID])

        let changed = expectation(description: "permission changed")
        withObservationTracking {
            _ = fixture.model.permission
        } onChange: {
            changed.fulfill()
        }
        fixture.controller.permission = .granted
        wait(for: [changed], timeout: 1)
        XCTAssertEqual(fixture.model.permission, .granted)
    }

    func testStopReleasesAllDetachesObserverAndIgnoresSubsequentEvents() async {
        let fixture = makeFixture(apps: [safari])
        fixture.model.setGain(0.5, for: safari.bundleID)
        XCTAssertEqual(fixture.controller.activeTaps.count, 1)

        fixture.model.stop()
        fixture.model.stop()

        XCTAssertEqual(fixture.source.stopObservingCount, 1)
        XCTAssertEqual(fixture.controller.releaseAllCount, 1)
        XCTAssertTrue(fixture.controller.activeTaps.isEmpty)
        XCTAssertTrue(fixture.model.apps.isEmpty)
        XCTAssertTrue(fixture.model.ignoredApps.isEmpty)

        fixture.source.setApps([music])
        fixture.source.emitChange()
        await flush()
        XCTAssertTrue(fixture.model.apps.isEmpty)
    }

    func testSourceChangeOffMainThreadUpdatesModelSafely() async {
        let fixture = makeFixture(apps: [])
        fixture.source.setApps([safari])

        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                fixture.source.emitChange()
                continuation.resume()
            }
        }
        await flush()

        XCTAssertEqual(fixture.model.apps, [safari])
    }
}

@MainActor
final class AppAudioStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "com.lucasstop.BudDockTests.appAudioStore.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        try await super.tearDown()
    }

    func testRoundTripCorruptedRecoveryAndNoPersonalData() {
        let store = AppAudioStore(defaults: defaults)
        XCTAssertNil(store.load())

        let snapshot = AppAudioStateSnapshot(
            settings: ["com.apple.Safari": AppAudioSetting(gain: 1.5, isMuted: false)],
            ignoredBundleIDs: [],
            isExpanded: true
        )
        store.save(snapshot)
        XCTAssertEqual(store.load(), snapshot)

        let rawData = defaults.data(forKey: AppAudioStore.storageKey)
        let rawString = rawData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        XCTAssertTrue(rawString.contains("com.apple.Safari"))
        XCTAssertFalse(rawString.contains("processObjectIDs"))

        defaults.set(Data("corrupted-json".utf8), forKey: AppAudioStore.storageKey)
        XCTAssertNil(store.load())
    }

    func testLoadClampsOutOfRangeValuesAndDropsNeutralEntries() throws {
        let store = AppAudioStore(defaults: defaults)
        let dirty = AppAudioStateSnapshot(
            settings: [
                "com.apple.Safari": AppAudioSetting(gain: 9, isMuted: false),
                "com.apple.Music": AppAudioSetting(gain: -2, isMuted: true),
                "com.google.Chrome": AppAudioSetting(gain: 1, isMuted: false),
                "": AppAudioSetting(gain: 0.5, isMuted: false)
            ],
            ignoredBundleIDs: ["", "com.apple.FaceTime"],
            isExpanded: true
        )
        defaults.set(try JSONEncoder().encode(dirty), forKey: AppAudioStore.storageKey)

        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.settings["com.apple.Safari"], AppAudioSetting(gain: 2, isMuted: false))
        XCTAssertEqual(loaded.settings["com.apple.Music"], AppAudioSetting(gain: 0, isMuted: true))
        XCTAssertNil(loaded.settings["com.google.Chrome"])
        XCTAssertNil(loaded.settings[""])
        XCTAssertEqual(loaded.ignoredBundleIDs, ["com.apple.FaceTime"])
        XCTAssertTrue(loaded.isExpanded)
    }
}
