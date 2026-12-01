import CoreAudio
import XCTest
@testable import BudDock

final class AppAudioOwnerResolverTests: XCTestCase {
    private let budDockBundleID = "com.lucasstop.BudDock"

    private func makeApp(
        pid: Int32,
        bundleID: String?,
        name: String?,
        path: String? = nil,
        policy: AppAudioRunningApp.ActivationPolicy = .regular
    ) -> AppAudioRunningApp {
        AppAudioRunningApp(
            pid: pid,
            bundleID: bundleID,
            localizedName: name,
            bundlePath: path,
            activationPolicy: policy
        )
    }

    private func makeRecord(
        pid: Int32,
        ppid: Int32? = nil,
        name: String? = nil,
        path: String? = nil
    ) -> AppAudioProcessRecord {
        AppAudioProcessRecord(pid: pid, parentPID: ppid, processName: name, executablePath: path)
    }

    private func makeSnapshot(
        objectID: UInt32,
        pid: Int32,
        bundleID: String?,
        output: Bool = true
    ) -> AppAudioProcessSnapshot {
        AppAudioProcessSnapshot(objectID: objectID, pid: pid, audioBundleID: bundleID, isRunningOutput: output)
    }

    func testRegularAppResolvedWithLocalizedNameAndInactiveFilteredOut() {
        let context = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [
                makeApp(pid: 100, bundleID: "com.apple.Music", name: "Música", path: "/System/Applications/Music.app"),
                makeApp(pid: 101, bundleID: "com.spotify.client", name: "Spotify", path: "/Applications/Spotify.app")
            ],
            processRecords: [:],
            bundleMetadataByPath: [:]
        )
        let snapshots = [
            makeSnapshot(objectID: 10, pid: 100, bundleID: "com.apple.Music", output: true),
            makeSnapshot(objectID: 11, pid: 101, bundleID: "com.spotify.client", output: false)
        ]

        let active = AppAudioOwnerResolver.activeApps(from: snapshots, context: context)
        XCTAssertEqual(active, [
            AppAudioApp(bundleID: "com.apple.Music", name: "Música", processObjectIDs: [10])
        ])
    }

    func testChromeHelpersGroupedIntoSingleOwnerViaOutermostAppBundle() {
        let chromePath = "/Applications/Google Chrome.app"
        let helperPath = "\(chromePath)/Contents/Frameworks/Google Chrome Framework.framework/"
            + "Versions/130/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper"
        let context = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [makeApp(pid: 744, bundleID: "com.google.Chrome", name: "Google Chrome", path: chromePath)],
            processRecords: [
                27187: makeRecord(pid: 27187, ppid: 744, name: "Helper", path: helperPath),
                27188: makeRecord(pid: 27188, ppid: 744, name: "Helper", path: helperPath),
                27189: makeRecord(pid: 27189, ppid: 744, name: "Helper", path: helperPath)
            ],
            bundleMetadataByPath: [
                chromePath: AppAudioBundleMetadata(bundleID: "com.google.Chrome", displayName: "Google Chrome")
            ]
        )
        let snapshots = [
            makeSnapshot(objectID: 130, pid: 27188, bundleID: "com.google.Chrome.helper", output: true),
            makeSnapshot(objectID: 128, pid: 27187, bundleID: "com.google.Chrome.helper", output: true),
            makeSnapshot(objectID: 129, pid: 27189, bundleID: "com.google.Chrome.helper", output: false)
        ]

        let active = AppAudioOwnerResolver.activeApps(from: snapshots, context: context)
        XCTAssertEqual(active, [
            AppAudioApp(bundleID: "com.google.Chrome", name: "Google Chrome", processObjectIDs: [128, 130])
        ])
    }

    func testReparentedHelperResolvedViaOutermostAppBundleAndBundleNameFallback() {
        let siriApp = "/System/Library/CoreServices/Siri.app"
        let siriPath = "\(siriApp)/Contents/XPCServices/SiriNCService.xpc/Contents/MacOS/SiriNCService"
        let context = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [],
            processRecords: [17699: makeRecord(pid: 17699, ppid: 1, name: "SiriNCService", path: siriPath)],
            bundleMetadataByPath: [siriApp: AppAudioBundleMetadata(bundleID: "com.apple.Siri", displayName: "Siri")]
        )
        let snapshot = makeSnapshot(objectID: 90, pid: 17699, bundleID: "com.apple.SiriNCService")

        let active = AppAudioOwnerResolver.activeApps(from: [snapshot], context: context)
        XCTAssertEqual(active, [
            AppAudioApp(bundleID: "com.apple.Siri", name: "Siri", processObjectIDs: [90])
        ])
    }

    func testHelperOutsideAppBundleResolvedViaParentPIDTree() {
        let player = makeApp(pid: 500, bundleID: "com.acme.Player", name: "Acme Player", path: "/Applications/Acme.app")
        let context = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [player],
            processRecords: [
                501: makeRecord(pid: 501, ppid: 500, name: "AcmeHelper"),
                502: makeRecord(pid: 502, ppid: 500, name: "AudioWorker")
            ],
            bundleMetadataByPath: [:]
        )
        let snapshots = [
            makeSnapshot(objectID: 40, pid: 501, bundleID: "com.acme.Player.helper"),
            makeSnapshot(objectID: 41, pid: 502, bundleID: "com.acme.MediaHelper")
        ]

        let active = AppAudioOwnerResolver.activeApps(from: snapshots, context: context)
        XCTAssertEqual(active, [
            AppAudioApp(bundleID: "com.acme.Player", name: "Acme Player", processObjectIDs: [40, 41])
        ])
    }

    func testTerminalCLIProcessNeverBecomesTerminalApp() {
        let context = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [
                makeApp(pid: 300, bundleID: "dev.warp.Warp-Stable", name: "Warp", path: "/Applications/Warp.app"),
                makeApp(pid: 400, bundleID: "com.apple.Terminal", name: "Terminal", path: "/Applications/Terminal.app")
            ],
            processRecords: [
                301: makeRecord(pid: 301, ppid: 300, name: "zsh", path: "/bin/zsh"),
                302: makeRecord(pid: 302, ppid: 301, name: "claude", path: "/usr/local/bin/claude"),
                303: makeRecord(pid: 303, ppid: 300, name: "claude", path: "/usr/local/bin/claude"),
                401: makeRecord(pid: 401, ppid: 400, name: "-zsh", path: "/bin/zsh"),
                402: makeRecord(pid: 402, ppid: 401, name: "afplay", path: "/usr/bin/afplay"),
                403: makeRecord(pid: 403, ppid: 401, name: "cli-helper", path: "/usr/local/bin/cli-helper")
            ],
            bundleMetadataByPath: [:]
        )
        let snapshots = [
            makeSnapshot(objectID: 61, pid: 302, bundleID: "com.anthropic.claude-code"),
            makeSnapshot(objectID: 62, pid: 303, bundleID: "com.anthropic.claude-code"),
            makeSnapshot(objectID: 63, pid: 402, bundleID: nil),
            makeSnapshot(objectID: 64, pid: 403, bundleID: "com.example.cli.helper")
        ]

        XCTAssertTrue(AppAudioOwnerResolver.activeApps(from: snapshots, context: context).isEmpty)
    }

    func testSafariWebKitGPUMappedToSafariOnlyWhileSafariIsRunning() {
        let gpuPath = "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/"
            + "com.apple.WebKit.GPU.xpc/Contents/MacOS/com.apple.WebKit.GPU"
        let safari = makeApp(pid: 800, bundleID: "com.apple.Safari", name: "Safari", path: "/Applications/Safari.app")
        let records: [Int32: AppAudioProcessRecord] = [
            801: makeRecord(pid: 801, ppid: 1, name: "WebKit.GPU", path: gpuPath)
        ]
        let gpuSnapshot = makeSnapshot(objectID: 201, pid: 801, bundleID: "com.apple.WebKit.GPU")
        let safariSnapshot = makeSnapshot(objectID: 200, pid: 800, bundleID: "com.apple.Safari")

        let runningContext = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [safari],
            processRecords: records,
            bundleMetadataByPath: [:]
        )
        XCTAssertEqual(
            AppAudioOwnerResolver.activeApps(from: [gpuSnapshot], context: runningContext),
            [AppAudioApp(bundleID: "com.apple.Safari", name: "Safari", processObjectIDs: [201])]
        )
        XCTAssertEqual(
            AppAudioOwnerResolver.activeApps(from: [gpuSnapshot, safariSnapshot], context: runningContext),
            [AppAudioApp(bundleID: "com.apple.Safari", name: "Safari", processObjectIDs: [200, 201])]
        )

        let stoppedContext = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [],
            processRecords: records,
            bundleMetadataByPath: [:]
        )
        XCTAssertTrue(AppAudioOwnerResolver.activeApps(from: [gpuSnapshot], context: stoppedContext).isEmpty)
    }

    func testExcludesBudDockItselfAndDaemonsWhileKeepingAccessoryApp() {
        let radioPath = "/Applications/MenuRadio.app"
        let daemonPath = "/System/Library/PrivateFrameworks/CoreAudio.framework/"
            + "Helpers/Daemon.app/Contents/MacOS/Daemon"
        let budDockApp = makeApp(
            pid: 900,
            bundleID: budDockBundleID,
            name: "BudDock",
            path: "/Applications/BudDock.app",
            policy: .accessory
        )
        let radioApp = makeApp(
            pid: 910,
            bundleID: "com.example.MenuRadio",
            name: "MenuRadio",
            path: radioPath,
            policy: .accessory
        )
        let context = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [budDockApp, radioApp],
            processRecords: [
                901: makeRecord(pid: 901, ppid: 1, name: "corespeechd", path: "/usr/libexec/corespeechd"),
                902: makeRecord(pid: 902, ppid: 1, name: "Daemon", path: daemonPath),
                903: makeRecord(pid: 903, ppid: 1, name: "tone-gen", path: "/tmp/tone-gen"),
                910: makeRecord(pid: 910, ppid: 1, name: "MenuRadio", path: "\(radioPath)/Contents/MacOS/MenuRadio")
            ],
            bundleMetadataByPath: [
                radioPath: AppAudioBundleMetadata(bundleID: "com.example.MenuRadio", displayName: "MenuRadio")
            ]
        )
        let snapshots = [
            makeSnapshot(objectID: 1, pid: 900, bundleID: budDockBundleID),
            makeSnapshot(objectID: 2, pid: 901, bundleID: "com.apple.CoreSpeech"),
            makeSnapshot(objectID: 3, pid: 902, bundleID: "com.apple.audio.Daemon"),
            makeSnapshot(objectID: 4, pid: 903, bundleID: nil),
            makeSnapshot(objectID: 5, pid: 910, bundleID: "com.example.MenuRadio")
        ]

        let active = AppAudioOwnerResolver.activeApps(from: snapshots, context: context)
        XCTAssertEqual(active, [
            AppAudioApp(bundleID: "com.example.MenuRadio", name: "MenuRadio", processObjectIDs: [5])
        ])
    }

    func testParentPIDCycleDoesNotLoopInfinitely() {
        let context = AppAudioResolutionContext(
            selfBundleID: budDockBundleID,
            runningApps: [],
            processRecords: [
                700: makeRecord(pid: 700, ppid: 701, name: "a"),
                701: makeRecord(pid: 701, ppid: 700, name: "b")
            ],
            bundleMetadataByPath: [:]
        )
        let snapshot = makeSnapshot(objectID: 77, pid: 700, bundleID: "com.example.orphan.helper")
        XCTAssertNil(AppAudioOwnerResolver.resolveOwner(for: snapshot, context: context))
    }

    func testOutermostAppBundlePathExtraction() {
        XCTAssertEqual(
            AppAudioOwnerResolver.outermostAppBundlePath(
                from: "/Applications/Google Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
            ),
            "/Applications/Google Chrome.app"
        )
        XCTAssertNil(
            AppAudioOwnerResolver.outermostAppBundlePath(
                from: "/System/Library/Frameworks/WebKit.framework/XPCServices/Helper.app/Contents/MacOS/Helper"
            )
        )
        XCTAssertNil(AppAudioOwnerResolver.outermostAppBundlePath(from: "/usr/bin/afplay"))
        XCTAssertNil(AppAudioOwnerResolver.outermostAppBundlePath(from: ""))
    }
}

final class AppAudioDiscoveryTests: XCTestCase {
    private struct ListenerBlockBox: @unchecked Sendable {
        let block: AudioObjectPropertyListenerBlock
    }

    private final class AtomicCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func increment() { lock.withLock { value += 1 } }
    }

    func testDefaultIgnoredBundleIDsContainCallsAudioRoutersAndDAWs() {
        let ignored = AppAudioDefaults.defaultIgnoredBundleIDs
        let expected: Set<String> = [
            "com.apple.FaceTime", "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2",
            "net.whatsapp.WhatsApp", "com.hnc.Discord",
            "com.rogueamoeba.audiohijack", "com.rogueamoeba.Loopback",
            "com.apple.logic10", "com.ableton.live", "com.avid.ProTools"
        ]
        XCTAssertTrue(expected.isSubset(of: ignored))
        XCTAssertFalse(ignored.contains("com.spotify.client"))
        XCTAssertFalse(ignored.contains("com.apple.Music"))
        XCTAssertFalse(ignored.contains("com.google.Chrome"))
        XCTAssertFalse(ignored.contains("com.apple.Safari"))
    }

    func testReconcileProcessIDsComputesRemovedAndAdded() {
        let diff = AppAudioDiscovery.reconcileProcessIDs(current: [10, 20, 30], latest: [20, 30, 40, 50])
        XCTAssertEqual(diff.removed, [10])
        XCTAssertEqual(diff.added, [40, 50])
    }

    func testBurstCoalescerCoalescesRapidEventsAndRespectsCancel() async {
        let queue = DispatchQueue(label: "com.lucasstop.BudDock.tests.coalescer")
        let coalescer = AppAudioBurstCoalescer(queue: queue, interval: 0.04)
        let counter = AtomicCounter()
        coalescer.setHandler { counter.increment() }

        for _ in 0..<10 { coalescer.trigger() }
        try? await Task.sleep(for: .milliseconds(90))
        XCTAssertEqual(counter.count, 1)

        coalescer.trigger()
        coalescer.cancel()
        try? await Task.sleep(for: .milliseconds(90))
        XCTAssertEqual(counter.count, 1)
    }

    /// Regressão: callbacks do CoreAudio rodam fora da main e não podem herdar `@MainActor`.
    func testCoreAudioListenerBlockRunsOffMainActor() async {
        let expectation = expectation(description: "listener block invoked off main")
        let box = await MainActor.run {
            ListenerBlockBox(block: AppAudioDiscovery.makeListenerBlock {
                expectation.fulfill()
            })
        }

        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                var address = AudioObjectPropertyAddress(
                    mSelector: kAudioHardwarePropertyProcessObjectList,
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
    }

    func testFakeAppAudioSourceTracksCallsAndEmitsChanges() {
        let spotify = AppAudioApp(bundleID: "com.spotify.client", name: "Spotify", processObjectIDs: [12])
        let source = FakeAppAudioSource(apps: [spotify])
        let counter = AtomicCounter()

        XCTAssertEqual(source.activeApps(), [spotify])
        XCTAssertEqual(source.activeAppsReadCount, 1)

        source.startObserving { counter.increment() }
        XCTAssertEqual(source.startObservingCount, 1)

        source.setApps([])
        XCTAssertEqual(counter.count, 1)
        XCTAssertTrue(source.activeApps().isEmpty)

        source.stopObserving()
        XCTAssertEqual(source.stopObservingCount, 1)

        source.emitChange()
        XCTAssertEqual(counter.count, 1)
    }
}
