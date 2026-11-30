import Observation
import os
import XCTest
@testable import BudDock

@MainActor
final class DeviceTests: XCTestCase {
    private final class FakeDevice: BatteryReporting {
        let deviceID: String
        let displayName: String
        var isConnected: Bool
        var batteries: [BatteryComponent] = []
        var requiresOutput = false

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

    func testLabelTextIgnoresCaseComponent() {
        let withCase = [part(.left, 80), part(.right, 90), part(.case, 95)]
        XCTAssertEqual(BatteryLabel.text(for: withCase), "L 80% · R 90%")
        XCTAssertEqual(BatteryLabel.text(for: [part(.left, 40), part(.case, 90)]), "L 40%")
        XCTAssertEqual(BatteryLabel.text(for: [part(.case, 90)]), "")
    }

    func testLabelWidthIsFixedPerComponentCount() {
        XCTAssertNil(BatteryLabel.width(for: []))
        XCTAssertEqual(BatteryLabel.width(for: [part(.left, 95)]), 84)
        XCTAssertEqual(BatteryLabel.width(for: [part(.left, 95), part(.right, 80)]), 136)
    }

    func testLabelWidthIgnoresCaseComponent() {
        let withCase = [part(.left, 80), part(.right, 90), part(.case, 95)]
        XCTAssertEqual(BatteryLabel.width(for: withCase), 136)
        XCTAssertEqual(BatteryLabel.width(for: [part(.left, 40), part(.case, 90)]), 84)
        XCTAssertNil(BatteryLabel.width(for: [part(.case, 90)]))
    }

    func testPrimaryPrefersTheDeviceThatIsPlaying() {
        let qcy = FakeDevice("a", name: "MeloBuds Pro")
        let jbl = FakeDevice("b", name: "JBL Tune 230NC")
        let registry = DeviceRegistry(devices: [qcy, jbl])

        XCTAssertTrue(registry.primary(playingOutputName: "JBL Tune 230NC") === jbl)
        XCTAssertTrue(registry.primary(playingOutputName: "meloBuds pro") === qcy)
    }

    func testPlayingMatchesEvenWhenTheDeviceIsNotConnectedYet() {
        let qcy = FakeDevice("a", name: "MeloBuds Pro", connected: false)
        let jbl = FakeDevice("b", name: "JBL TUNE FLEX", connected: false)
        let registry = DeviceRegistry(devices: [qcy, jbl])

        XCTAssertTrue(registry.playing(outputName: "JBL TUNE FLEX") === jbl)
        XCTAssertNil(registry.playing(outputName: "MacBook Pro Speakers"))
        XCTAssertNil(registry.playing(outputName: nil))
        XCTAssertNil(registry.primary(playingOutputName: "JBL TUNE FLEX"))
    }

    func testDeviceThatRequiresOutputIsConnectedOnlyWhileItsOutputExists() {
        let qcy = FakeDevice("a", name: "MeloBuds Pro")
        let jbl = FakeDevice("b", name: "JBL TUNE FLEX")
        jbl.requiresOutput = true
        let registry = DeviceRegistry(devices: [qcy, jbl])
        XCTAssertEqual(registry.connected.count, 2)

        registry.outputNames = { ["MacBook Pro Speakers"] }
        XCTAssertEqual(registry.connected.map(\.deviceID), ["a"])
        XCTAssertNil(registry.playingConnected(outputName: "JBL TUNE FLEX"))

        registry.outputNames = { ["MacBook Pro Speakers", "JBL TUNE FLEX"] }
        XCTAssertTrue(registry.playingConnected(outputName: "JBL TUNE FLEX") === jbl)
        XCTAssertNil(registry.playingConnected(outputName: "MacBook Pro Speakers"))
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

    func testRegistryAddAppendsAndIgnoresDuplicateID() {
        let qcy = FakeDevice("qcy", name: "MeloBuds Pro")
        let jbl = FakeDevice("jbl.1", name: "JBL TUNE FLEX")
        let duplicate = FakeDevice("jbl.1", name: "JBL TUNE FLEX")
        let registry = DeviceRegistry(devices: [qcy])

        registry.add(jbl)
        registry.add(duplicate)

        XCTAssertEqual(registry.devices.count, 2)
        XCTAssertTrue(registry.devices[1] === jbl)
        XCTAssertTrue(registry.primary(playingOutputName: "JBL TUNE FLEX") === jbl)
    }

    func testRegistryRemoveDeletesMatchingDevice() {
        let qcy = FakeDevice("qcy", name: "MeloBuds Pro")
        let jbl = FakeDevice("jbl.1", name: "JBL TUNE FLEX")
        let registry = DeviceRegistry(devices: [qcy, jbl])

        registry.remove(deviceID: "jbl.1")
        registry.remove(deviceID: "missing")

        XCTAssertEqual(registry.devices.map(\.deviceID), ["qcy"])
        XCTAssertEqual(registry.connected.map(\.deviceID), ["qcy"])
    }

    func testRegistryDevicesChangesNotifyObservers() {
        let registry = DeviceRegistry()
        let jbl = FakeDevice("jbl.1", name: "JBL TUNE FLEX")

        let addNotified = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = registry.devices.count
        } onChange: {
            addNotified.withLock { $0 = true }
        }
        registry.add(jbl)
        XCTAssertTrue(addNotified.withLock { $0 })

        let removeNotified = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = registry.devices.count
        } onChange: {
            removeNotified.withLock { $0 = true }
        }
        registry.remove(deviceID: "jbl.1")
        XCTAssertTrue(removeNotified.withLock { $0 })
    }
}
