import Observation
import os
import XCTest
@testable import BudDock

@MainActor
final class JBLDiscoveryTests: XCTestCase {
    private let flexID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let tune230ID = UUID(uuidString: "66666666-7777-8888-9999-AAAAAAAAAAAA")!

    private func part(_ kind: BatteryComponent.Kind, _ percent: Int, charging: Bool = false) -> BatteryComponent {
        BatteryComponent(kind: kind, percent: percent, isCharging: charging)
    }

    private func drainEvents() async {
        // O consumo do stream roda em outra Task; sob carga cinco yields não bastavam.
        for _ in 0..<20 {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func testDiscoveryRegistersSingleDeviceWithoutDuplicates() async {
        let link = FakeJBLLink()
        let registry = DeviceRegistry()
        let discovery = JBLDiscovery(link: link, registry: registry, scheduler: { _, _ in {} })

        discovery.start()
        XCTAssertEqual(link.startCount, 1)

        link.emit(.discovered(peripheralID: flexID, name: "JBL TUNE FLEX-LE"))
        link.emit(.discovered(peripheralID: flexID, name: "JBL TUNE FLEX-LE"))
        await drainEvents()

        XCTAssertEqual(registry.devices.count, 1)
        XCTAssertEqual(registry.devices.first?.deviceID, "jbl.11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(registry.devices.first?.displayName, "JBL TUNE FLEX")
        XCTAssertEqual(registry.devices.first?.isConnected, false)
        discovery.stop()
    }

    func testReadingUpdatesMatchingDeviceAndTriggersAlerts() async {
        let now = Date(timeIntervalSince1970: 2_000)
        let link = FakeJBLLink()
        let registry = DeviceRegistry()
        let notifier = FakeBatteryNotifier()
        let discovery = JBLDiscovery(
            link: link,
            registry: registry,
            notifier: notifier,
            alertSettings: { .allEnabled },
            now: { now },
            scheduler: { _, _ in {} }
        )

        discovery.start()
        link.emit(.discovered(peripheralID: flexID, name: "JBL TUNE FLEX-LE"))
        link.emit(.discovered(peripheralID: tune230ID, name: "JBL Tune 230NC TWS-LE"))
        let batteries = [part(.left, 20), part(.right, 80), part(.case, 90)]
        link.emit(.reading(JBLReading(
            peripheralID: flexID,
            name: "JBL TUNE FLEX-LE",
            batteries: batteries,
            receivedAt: now
        )))
        await drainEvents()

        XCTAssertEqual(registry.devices.count, 2)
        let flex = registry.devices[0]
        let tune230 = registry.devices[1]
        XCTAssertTrue(flex.isConnected)
        XCTAssertEqual(flex.batteries, batteries)
        XCTAssertFalse(tune230.isConnected)
        XCTAssertTrue(tune230.batteries.isEmpty)
        XCTAssertEqual(notifier.alerts, [
            BatteryAlert(kind: .left, severity: .low, percent: 20, deviceID: flex.deviceID)
        ])
        discovery.stop()
    }

    func testReadingWithoutPriorDiscoveryRegistersDevice() async {
        let now = Date(timeIntervalSince1970: 2_000)
        let link = FakeJBLLink()
        let registry = DeviceRegistry()
        let discovery = JBLDiscovery(link: link, registry: registry, now: { now }, scheduler: { _, _ in {} })

        discovery.start()
        let batteries = [part(.left, 30), part(.right, 80), part(.case, 90)]
        link.emit(.reading(JBLReading(
            peripheralID: flexID,
            name: "JBL TUNE FLEX-LE",
            batteries: batteries,
            receivedAt: now
        )))
        await drainEvents()

        XCTAssertEqual(registry.devices.count, 1)
        XCTAssertEqual(registry.devices.first?.displayName, "JBL TUNE FLEX")
        XCTAssertEqual(registry.devices.first?.isConnected, true)
        XCTAssertEqual(registry.devices.first?.batteries, batteries)
        discovery.stop()
    }

    func testDisconnectedMarksDeviceOfflineWithoutRemovingIt() async {
        let now = Date(timeIntervalSince1970: 2_000)
        let link = FakeJBLLink()
        let registry = DeviceRegistry()
        let discovery = JBLDiscovery(link: link, registry: registry, now: { now }, scheduler: { _, _ in {} })

        discovery.start()
        link.emit(.discovered(peripheralID: flexID, name: "JBL TUNE FLEX-LE"))
        link.emit(.reading(JBLReading(
            peripheralID: flexID,
            name: "JBL TUNE FLEX-LE",
            batteries: [part(.left, 40), part(.right, 80), part(.case, 90)],
            receivedAt: now
        )))
        await drainEvents()
        XCTAssertEqual(registry.connected.count, 1)

        link.emit(.disconnected(peripheralID: flexID))
        await drainEvents()

        XCTAssertEqual(registry.devices.count, 1)
        XCTAssertTrue(registry.connected.isEmpty)
        XCTAssertEqual(registry.devices.first?.isConnected, false)
        discovery.stop()
    }

    func testPeriodicQueryRequestsBatteryAndRefreshesExpiry() async {
        var current = Date(timeIntervalSince1970: 2_000)
        let link = FakeJBLLink()
        let registry = DeviceRegistry()
        var scheduledInterval: TimeInterval?
        var tick: (@MainActor () -> Void)?
        var cancelled = false

        let discovery = JBLDiscovery(
            link: link,
            registry: registry,
            now: { current },
            scheduler: { interval, action in
                scheduledInterval = interval
                tick = action
                return { cancelled = true }
            }
        )

        discovery.start()
        XCTAssertEqual(scheduledInterval, JBLProtocol.queryInterval)

        link.emit(.discovered(peripheralID: flexID, name: "JBL TUNE FLEX-LE"))
        link.emit(.discovered(peripheralID: tune230ID, name: "JBL Tune 230NC TWS-LE"))
        link.emit(.reading(JBLReading(
            peripheralID: flexID,
            name: "JBL TUNE FLEX-LE",
            batteries: [part(.left, 40), part(.right, 80), part(.case, 90)],
            receivedAt: current
        )))
        await drainEvents()

        let flex = registry.devices[0]
        let expiredNotified = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = flex.isConnected
        } onChange: {
            expiredNotified.withLock { $0 = true }
        }

        current = current.addingTimeInterval(JBLProtocol.queryInterval)
        tick?()
        XCTAssertEqual(link.requested, [flexID, tune230ID])
        XCTAssertTrue(flex.isConnected)
        XCTAssertFalse(expiredNotified.withLock { $0 })

        current = current.addingTimeInterval(JBLProtocol.readingLifetime)
        tick?()
        XCTAssertEqual(link.requested, [flexID, tune230ID, flexID, tune230ID])
        XCTAssertFalse(flex.isConnected)
        XCTAssertTrue(expiredNotified.withLock { $0 })

        discovery.stop()
        XCTAssertTrue(cancelled)
    }

    func testStopStopsLinkCancelsSchedulerAndIgnoresSubsequentEvents() async {
        let link = FakeJBLLink()
        let registry = DeviceRegistry()
        var tick: (@MainActor () -> Void)?
        var cancelled = false

        let discovery = JBLDiscovery(
            link: link,
            registry: registry,
            scheduler: { _, action in
                tick = action
                return { cancelled = true }
            }
        )

        discovery.start()
        link.emit(.discovered(peripheralID: flexID, name: "JBL TUNE FLEX-LE"))
        await drainEvents()
        XCTAssertEqual(registry.devices.count, 1)

        discovery.stop()
        XCTAssertEqual(link.stopCount, 1)
        XCTAssertTrue(cancelled)

        link.emit(.discovered(peripheralID: tune230ID, name: "JBL Tune 230NC TWS-LE"))
        await drainEvents()
        tick?()

        XCTAssertEqual(registry.devices.count, 1)
        XCTAssertTrue(link.requested.isEmpty)
    }
}
