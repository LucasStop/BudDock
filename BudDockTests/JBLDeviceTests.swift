import Observation
import os
import XCTest
@testable import BudDock

@MainActor
final class JBLDeviceTests: XCTestCase {
    private let sampleID = UUID(uuidString: "A1B2C3D4-E5F6-4789-ABCD-0123456789EF")!

    private func part(_ kind: BatteryComponent.Kind, _ percent: Int, charging: Bool = false) -> BatteryComponent {
        BatteryComponent(kind: kind, percent: percent, isCharging: charging)
    }

    private func reading(
        id: UUID? = nil,
        name: String = "JBL TUNE FLEX-LE",
        batteries: [BatteryComponent],
        at date: Date
    ) -> JBLReading {
        JBLReading(peripheralID: id ?? sampleID, name: name, batteries: batteries, receivedAt: date)
    }

    func testDeviceIDUsesLowercasedUUIDWithJBLPrefix() {
        let device = JBLDevice(peripheralID: sampleID, name: "JBL TUNE FLEX-LE")
        XCTAssertEqual(device.deviceID, "jbl.a1b2c3d4-e5f6-4789-abcd-0123456789ef")
    }

    func testDisplayNameStripsLESuffix() {
        XCTAssertEqual(JBLDevice(peripheralID: sampleID, name: "JBL TUNE FLEX-LE").displayName, "JBL TUNE FLEX")
        XCTAssertEqual(
            JBLDevice(peripheralID: sampleID, name: "JBL Tune 230NC TWS-LE").displayName,
            "JBL Tune 230NC TWS"
        )
        XCTAssertEqual(JBLDevice(peripheralID: sampleID, name: "JBL TUNE FLEX").displayName, "JBL TUNE FLEX")
        XCTAssertEqual(JBLDevice(peripheralID: sampleID, name: "JBL TUNE FLEX-le").displayName, "JBL TUNE FLEX")
    }

    func testStartsDisconnectedUntilReadingArrives() {
        let start = Date(timeIntervalSince1970: 1_000)
        let device = JBLDevice(peripheralID: sampleID, name: "JBL TUNE FLEX-LE", now: { start })

        XCTAssertFalse(device.isConnected)
        XCTAssertTrue(device.batteries.isEmpty)

        let expected = [part(.left, 40), part(.right, 80), part(.case, 90)]
        device.receive(reading(batteries: expected, at: start))

        XCTAssertTrue(device.isConnected)
        XCTAssertEqual(device.batteries, expected)
    }

    func testReadingExpiresAfterLifetimeAndRefreshExpiryNotifiesObservers() {
        var current = Date(timeIntervalSince1970: 1_000)
        let device = JBLDevice(peripheralID: sampleID, name: "JBL TUNE FLEX-LE", now: { current })

        device.receive(reading(batteries: [part(.left, 40), part(.right, 80), part(.case, 90)], at: current))
        XCTAssertTrue(device.isConnected)

        let notified = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = device.isConnected
        } onChange: {
            notified.withLock { $0 = true }
        }

        current = current.addingTimeInterval(JBLProtocol.readingLifetime - 1)
        device.refreshExpiry()
        XCTAssertTrue(device.isConnected)
        XCTAssertFalse(notified.withLock { $0 })

        current = current.addingTimeInterval(1)
        XCTAssertFalse(device.isConnected)
        device.refreshExpiry()
        XCTAssertTrue(notified.withLock { $0 })
        XCTAssertFalse(device.isConnected)

        current = current.addingTimeInterval(10)
        device.receive(reading(batteries: [part(.left, 30), part(.right, 80), part(.case, 90)], at: current))
        XCTAssertTrue(device.isConnected)
    }

    func testDisconnectMarksDeviceOfflineUntilNextReading() {
        let start = Date(timeIntervalSince1970: 1_000)
        let device = JBLDevice(peripheralID: sampleID, name: "JBL TUNE FLEX-LE", now: { start })
        let expected = [part(.left, 40), part(.right, 80), part(.case, 90)]

        device.receive(reading(batteries: expected, at: start))
        XCTAssertTrue(device.isConnected)

        device.markDisconnected()
        XCTAssertFalse(device.isConnected)
        XCTAssertEqual(device.batteries, expected)

        device.receive(reading(batteries: [part(.left, 30), part(.right, 80), part(.case, 90)], at: start))
        XCTAssertTrue(device.isConnected)
    }

    func testAlertsNotifyPerComponentWithJBLDeviceID() {
        let start = Date(timeIntervalSince1970: 1_000)
        let notifier = FakeBatteryNotifier()
        let device = JBLDevice(
            peripheralID: sampleID,
            name: "JBL TUNE FLEX-LE",
            notifier: notifier,
            alertSettings: { .allEnabled },
            now: { start }
        )

        device.receive(reading(batteries: [part(.left, 20), part(.right, 80), part(.case, 90)], at: start))
        XCTAssertEqual(notifier.alerts, [
            BatteryAlert(kind: .left, severity: .low, percent: 20, deviceID: device.deviceID)
        ])

        device.receive(reading(batteries: [part(.left, 18), part(.right, 10), part(.case, 20)], at: start))
        XCTAssertEqual(notifier.alerts, [
            BatteryAlert(kind: .left, severity: .low, percent: 20, deviceID: device.deviceID),
            BatteryAlert(kind: .right, severity: .critical, percent: 10, deviceID: device.deviceID),
            BatteryAlert(kind: .case, severity: .low, percent: 20, deviceID: device.deviceID)
        ])

        device.receive(reading(batteries: [part(.left, 10), part(.right, 10), part(.case, 10)], at: start))
        XCTAssertEqual(notifier.alerts, [
            BatteryAlert(kind: .left, severity: .low, percent: 20, deviceID: device.deviceID),
            BatteryAlert(kind: .right, severity: .critical, percent: 10, deviceID: device.deviceID),
            BatteryAlert(kind: .case, severity: .low, percent: 20, deviceID: device.deviceID),
            BatteryAlert(kind: .left, severity: .critical, percent: 10, deviceID: device.deviceID),
            BatteryAlert(kind: .case, severity: .critical, percent: 10, deviceID: device.deviceID)
        ])
    }

    func testAlertsRespectHysteresisChargingAndSettings() {
        let start = Date(timeIntervalSince1970: 1_000)
        let notifier = FakeBatteryNotifier()
        let settings = OSAllocatedUnfairLock(initialState: BatteryAlertSettings.allEnabled)
        let device = JBLDevice(
            peripheralID: sampleID,
            name: "JBL TUNE FLEX-LE",
            notifier: notifier,
            alertSettings: { settings.withLock { $0 } },
            now: { start }
        )

        device.receive(reading(batteries: [part(.left, 20)], at: start))
        XCTAssertEqual(notifier.alerts.count, 1)

        // 25% ainda não passa da histerese (20 + 5); desconexão breve também não rearma.
        device.receive(reading(batteries: [part(.left, 25)], at: start))
        device.markDisconnected()
        device.receive(reading(batteries: [part(.left, 19)], at: start))
        XCTAssertEqual(notifier.alerts.count, 1)

        // 26% rearma o limite de 20%.
        device.receive(reading(batteries: [part(.left, 26)], at: start))
        device.receive(reading(batteries: [part(.left, 19)], at: start))
        XCTAssertEqual(notifier.alerts.count, 2)

        // Carregando rearma o crítico.
        device.receive(reading(batteries: [part(.left, 10)], at: start))
        XCTAssertEqual(notifier.alerts.count, 3)
        device.receive(reading(batteries: [part(.left, 10, charging: true)], at: start))
        device.receive(reading(batteries: [part(.left, 10)], at: start))
        XCTAssertEqual(notifier.alerts.count, 4)

        settings.withLock { $0 = .allDisabled }
        device.receive(reading(batteries: [part(.right, 5)], at: start))
        XCTAssertEqual(notifier.alerts.count, 4)
    }
}
