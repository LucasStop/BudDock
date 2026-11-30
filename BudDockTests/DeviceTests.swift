import XCTest
@testable import BudDock

@MainActor
final class DeviceTests: XCTestCase {
    private final class FakeDevice: BatteryReporting {
        let deviceID: String
        let displayName: String
        var isConnected: Bool
        var batteries: [BatteryComponent] = []

        init(_ id: String, name: String, connected: Bool = true) {
            deviceID = id
            displayName = name
            isConnected = connected
        }
    }

    private func part(_ kind: BatteryComponent.Kind, _ percent: Int, charging: Bool = false) -> BatteryComponent {
        BatteryComponent(kind: kind, percent: percent, isCharging: charging)
    }

    func testLabelTextForOneAndTwoComponents() {
        XCTAssertEqual(BatteryLabel.text(for: []), "")
        XCTAssertEqual(BatteryLabel.text(for: [part(.left, 95)]), "L 95%")
        XCTAssertEqual(BatteryLabel.text(for: [part(.left, 95), part(.right, 80)]), "L 95% · R 80%")
        XCTAssertEqual(BatteryLabel.text(for: [part(.single, 60)]), "B 60%")
    }

    func testLabelWidthIsFixedPerComponentCount() {
        XCTAssertNil(BatteryLabel.width(for: []))
        XCTAssertEqual(BatteryLabel.width(for: [part(.left, 95)]), 84)
        XCTAssertEqual(BatteryLabel.width(for: [part(.left, 95), part(.right, 80)]), 136)
    }

    func testPrimaryPrefersTheDeviceThatIsPlaying() {
        let qcy = FakeDevice("a", name: "MeloBuds Pro")
        let jbl = FakeDevice("b", name: "JBL Tune 230NC")
        let registry = DeviceRegistry(devices: [qcy, jbl])

        XCTAssertTrue(registry.primary(playingOutputName: "JBL Tune 230NC") === jbl)
        XCTAssertTrue(registry.primary(playingOutputName: "meloBuds pro") === qcy)
    }

    func testPrimaryFallsBackToFirstConnected() {
        let off = FakeDevice("a", name: "MeloBuds Pro", connected: false)
        let online = FakeDevice("b", name: "JBL Tune 230NC")
        let registry = DeviceRegistry(devices: [off, online])

        XCTAssertTrue(registry.primary(playingOutputName: "MacBook Speakers") === online)
        XCTAssertTrue(registry.primary(playingOutputName: nil) === online)
        XCTAssertTrue(registry.primary(playingOutputName: "MeloBuds Pro") === online)
    }

    func testPrimaryIsNilWithoutConnectedDevice() {
        let registry = DeviceRegistry(devices: [FakeDevice("a", name: "MeloBuds Pro", connected: false)])
        XCTAssertNil(registry.primary(playingOutputName: "MeloBuds Pro"))
    }

    func testAlertsAreScopedPerDevice() {
        var policy = BatteryAlertPolicy()
        let low = [part(.single, 20)]

        let first = policy.evaluate(deviceID: "a", components: low, settings: .allEnabled)
        let second = policy.evaluate(deviceID: "b", components: low, settings: .allEnabled)
        let repeated = policy.evaluate(deviceID: "a", components: low, settings: .allEnabled)

        XCTAssertEqual(first, [BatteryAlert(kind: .single, severity: .low, percent: 20, deviceID: "a")])
        XCTAssertEqual(second, [BatteryAlert(kind: .single, severity: .low, percent: 20, deviceID: "b")])
        XCTAssertTrue(repeated.isEmpty)
    }

    func testAlertsTrackEachComponentIndependently() {
        var policy = BatteryAlertPolicy()
        _ = policy.evaluate(deviceID: "a", components: [part(.left, 20), part(.case, 80)], settings: .allEnabled)
        let next = [part(.left, 19), part(.case, 20)]
        let alerts = policy.evaluate(deviceID: "a", components: next, settings: .allEnabled)

        XCTAssertEqual(alerts, [BatteryAlert(kind: .case, severity: .low, percent: 20, deviceID: "a")])
    }
}
