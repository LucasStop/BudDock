import QCYKit
import XCTest
@testable import QCYBattery

@MainActor
private final class FakeAmbientSampler: AmbientNoiseSampling {
    var results: [Result<Float, AmbientNoiseError>] = []
    private(set) var sampleCount = 0
    /// Chamado durante a captura, como o CoreAudio faria ao ligar o microfone.
    var duringSample: (() -> Void)?
    /// Chamado ao terminar a captura, quando o dispositivo de entrada deixa de estar em uso.
    var afterSample: (() -> Void)?

    func sampleLevel(duration: Duration) async throws -> Float {
        sampleCount += 1
        defer { afterSample?() }
        duringSample?()
        return try results.removeFirst().get()
    }
}

@MainActor
final class AmbientNoiseCoordinatorTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "com.lucasstop.QCYBatteryTests.ambient.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        try await super.tearDown()
    }

    private struct Fixture {
        let link: ContextFakeLink
        let preferences: PreferencesModel
        let callMonitor: FakeCallActivityMonitor
        let sampler: FakeAmbientSampler
        let coordinator: ContextRuleCoordinator
    }

    private func makeFixture(
        ambientOn: Bool = true,
        callRuleEnabled: Bool = false,
        pauseDuringCalls: Bool = true
    ) -> Fixture {
        var settings = AmbientNoiseSettings.default
        settings.enabled = ambientOn
        settings.pauseDuringCalls = pauseDuringCalls
        defaults.set(try? JSONEncoder().encode(settings), forKey: "preferences.ambientNoise")
        defaults.set(callRuleEnabled, forKey: "preferences.contextRule.call.enabled")

        let link = ContextFakeLink()
        link.autoEchoANC = true
        let model = QCYViewModel(link: link, writeTimeout: .seconds(1))
        let preferences = PreferencesModel(
            defaults: defaults,
            policyApplier: FakeContextActivationPolicy(),
            loginController: FakeContextLoginController(),
            notifier: NoOpBatteryNotifier()
        )
        let callMonitor = FakeCallActivityMonitor()
        let sampler = FakeAmbientSampler()
        let coordinator = ContextRuleCoordinator(
            model: model,
            preferences: preferences,
            hotKeyRegistrar: NoOpGlobalHotKeyRegistrar(),
            callMonitor: callMonitor,
            ambientSampler: sampler,
            ambientSettleDelay: .zero,
            runnerFactory: {
                QCYIntentRunner(
                    model: $0,
                    connectionTimeout: .milliseconds(120),
                    writeTimeout: .milliseconds(250),
                    pollInterval: .milliseconds(10)
                )
            }
        )
        return Fixture(
            link: link,
            preferences: preferences,
            callMonitor: callMonitor,
            sampler: sampler,
            coordinator: coordinator
        )
    }

    private func ancState(_ mode: UInt8) -> QCYState {
        var snapshot = QCYState()
        snapshot.left = QCYBatteryLevel(raw: 90)
        snapshot.right = QCYBatteryLevel(raw: 91)
        snapshot.ancScene = QCYANScene(mode: mode, subScene: 0x02, noiseValue: 0x00)
        return snapshot
    }

    private func flush(_ duration: Duration = .milliseconds(40)) async {
        try? await Task.sleep(for: duration)
    }

    func testDisabledNeverSamples() async {
        let fixture = makeFixture(ambientOn: false)
        fixture.link.onState?(ancState(0x01))
        await fixture.coordinator.ambientTick()
        XCTAssertEqual(fixture.sampler.sampleCount, 0)
        XCTAssertEqual(fixture.coordinator.ambientStatus, .off)
    }

    func testAppliesBandTargetWhenANCIsOn() async {
        let fixture = makeFixture()
        fixture.link.onState?(ancState(0x01))
        await flush()
        fixture.sampler.results = [.success(-20)]

        await fixture.coordinator.ambientTick()

        XCTAssertEqual(fixture.link.sent, [.anc(.noisy, level: 3)])
        XCTAssertEqual(fixture.coordinator.ambientStatus, .measuring(.loud))
        XCTAssertEqual(fixture.coordinator.ambientLevel, -20)
    }

    func testDoesNotTouchNormalOrTransparency() async {
        let fixture = makeFixture()
        fixture.link.onState?(ancState(0x02))
        await flush()
        fixture.sampler.results = [.success(-20)]

        await fixture.coordinator.ambientTick()

        XCTAssertEqual(fixture.sampler.sampleCount, 0)
        XCTAssertTrue(fixture.link.sent.isEmpty)
        XCTAssertEqual(fixture.coordinator.ambientStatus, .waiting)
    }

    func testPausesDuringCall() async {
        let fixture = makeFixture()
        fixture.link.onState?(ancState(0x01))
        await flush()
        fixture.callMonitor.simulateCall(true)

        await fixture.coordinator.ambientTick()

        XCTAssertEqual(fixture.sampler.sampleCount, 0)
        XCTAssertEqual(fixture.coordinator.ambientStatus, .pausedByCall)
    }

    func testDeniedMicrophoneShowsStatusAndDoesNotWrite() async {
        let fixture = makeFixture()
        fixture.link.onState?(ancState(0x01))
        await flush()
        fixture.sampler.results = [.failure(.denied)]

        await fixture.coordinator.ambientTick()

        XCTAssertEqual(fixture.coordinator.ambientStatus, .denied)
        XCTAssertTrue(fixture.link.sent.isEmpty)
    }

    func testOwnMicrophoneUseIsNotTreatedAsCall() async {
        // Regra de chamada ligada: o aviso do CoreAudio causado pela captura não pode virar "Transparência".
        let fixture = makeFixture(callRuleEnabled: true)
        fixture.coordinator.start()
        fixture.link.onState?(ancState(0x01))
        await flush()
        fixture.sampler.results = [.success(-70)]
        fixture.sampler.duringSample = { [monitor = fixture.callMonitor] in monitor.simulateCall(true) }
        fixture.sampler.afterSample = { [monitor = fixture.callMonitor] in monitor.simulateCall(false) }

        await fixture.coordinator.ambientTick()
        await flush(.milliseconds(80))

        XCTAssertFalse(fixture.coordinator.isCallActive)
        XCTAssertFalse(fixture.link.sent.contains(QCYANCChoice.transparency.packet))
        fixture.coordinator.stop()
    }

    func testSettingsPersistAndToggleStartsAndStopsLoop() async {
        let fixture = makeFixture(ambientOn: false)
        fixture.coordinator.start()
        var settings = fixture.preferences.ambientNoise
        settings.enabled = true
        settings.sensitivity = 3
        fixture.coordinator.updateAmbient(settings)
        XCTAssertEqual(fixture.coordinator.ambientStatus, .waiting)
        XCTAssertEqual(fixture.callMonitor.startCount, 1)

        let reloaded = PreferencesModel(
            defaults: defaults,
            policyApplier: FakeContextActivationPolicy(),
            loginController: FakeContextLoginController(),
            notifier: NoOpBatteryNotifier()
        )
        XCTAssertEqual(reloaded.ambientNoise, settings)

        settings.enabled = false
        fixture.coordinator.updateAmbient(settings)
        XCTAssertEqual(fixture.coordinator.ambientStatus, .off)
        fixture.coordinator.stop()
    }
}
