import CoreBluetooth
import XCTest
@testable import BudDock

@MainActor
private final class JBLLinkEventRecorder {
    private(set) var events: [JBLLinkEvent] = []
    private(set) var isFinished = false
    private var task: Task<Void, Never>?

    init(stream: AsyncStream<JBLLinkEvent>) {
        task = Task { @MainActor [weak self] in
            for await event in stream {
                self?.events.append(event)
            }
            self?.isFinished = true
        }
    }

    func drain() async {
        for _ in 0..<5 {
            await Task.yield()
        }
    }

    func waitUntilFinished() async {
        await task?.value
    }

    func cancel() {
        task?.cancel()
    }
}

@MainActor
private struct JBLClientFixture {
    let transport: FakeJBLBLETransport
    let scheduler: FakeJBLBLEScheduler
    let client: JBLBLEClient
    let recorder: JBLLinkEventRecorder
}

@MainActor
final class JBLBLEClientTests: XCTestCase {
    private static let flexName = "JBL TUNE FLEX-LE"
    private static let tuneName = "JBL TUNE230NC TWS-LE"
    private static let flexFrame40 = Data([
        0xAA, 0x25, 0x0D, 0x01, 0x00, 0x00, 0x28, 0x50,
        0x00, 0x5A, 0x90, 0x0E, 0x84, 0x0F, 0x64, 0x10
    ])
    private static let flexFrame30 = Data([
        0xAA, 0x25, 0x0D, 0x01, 0x00, 0x00, 0x1E, 0x50,
        0x00, 0x5A, 0x44, 0x0E, 0x84, 0x0F, 0x64, 0x10
    ])

    func testDiscoversOnlyJBLPrefixedNamesAndEmitsOncePerPeripheral() async {
        let fixture = await makeFixture()
        defer { fixture.recorder.cancel() }

        fixture.client.start()
        XCTAssertEqual(fixture.transport.activateCount, 1)
        XCTAssertEqual(fixture.transport.startScanningCount, 1)

        for ignored in [nil, "", "AirPods Pro", "MeloBuds Pro", "jbl tune flex"] {
            fixture.transport.simulateDiscovered(peripheralID: UUID(), name: ignored)
        }

        let flexID = UUID()
        let tuneID = UUID()
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.simulateDiscovered(peripheralID: tuneID, name: Self.tuneName)
        await fixture.recorder.drain()

        XCTAssertEqual(
            fixture.recorder.events,
            [
                .discovered(peripheralID: flexID, name: Self.flexName),
                .discovered(peripheralID: tuneID, name: Self.tuneName)
            ]
        )
        XCTAssertEqual(fixture.transport.connectedPeripherals, [flexID, tuneID])
    }

    func testBluetoothOffOrUnauthorizedDoesNotEmitAndResumesWhenPoweredOn() async {
        let fixture = await makeFixture(initialState: .poweredOff)
        defer { fixture.recorder.cancel() }
        let flexID = UUID()

        fixture.client.start()
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.simulateState(.unauthorized)
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        await fixture.recorder.drain()

        XCTAssertTrue(fixture.recorder.events.isEmpty)
        XCTAssertTrue(fixture.transport.connectedPeripherals.isEmpty)
        XCTAssertEqual(fixture.transport.startScanningCount, 0)

        fixture.transport.simulateState(.poweredOn)
        XCTAssertEqual(fixture.transport.startScanningCount, 1)

        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        await fixture.recorder.drain()

        XCTAssertEqual(fixture.recorder.events, [.discovered(peripheralID: flexID, name: Self.flexName)])
        XCTAssertEqual(fixture.transport.connectedPeripherals, [flexID])
    }

    func testConnectsSubscribesAndWritesOnlyTheTwoExpectedMessagesInOrder() async {
        let fixture = await makeFixture()
        defer { fixture.recorder.cancel() }
        let flexID = UUID()

        fixture.client.start()
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.simulateConnected(peripheralID: flexID)
        XCTAssertEqual(
            fixture.transport.serviceDiscoveries,
            [.init(peripheralID: flexID, serviceUUIDs: [JBLProtocol.service])]
        )

        fixture.transport.simulateServicesDiscovered(peripheralID: flexID)
        let expectedChars = [JBLProtocol.notifyCharacteristic, JBLProtocol.writeCharacteristic]
        XCTAssertEqual(
            fixture.transport.characteristicDiscoveries,
            [.init(peripheralID: flexID, serviceUUID: JBLProtocol.service, characteristicUUIDs: expectedChars)]
        )

        fixture.transport.simulateCharacteristicsDiscovered(peripheralID: flexID)
        XCTAssertEqual(
            fixture.transport.notifySubscriptions,
            [.init(peripheralID: flexID, characteristicUUID: JBLProtocol.notifyCharacteristic, enabled: true)]
        )
        XCTAssertTrue(fixture.transport.writes.isEmpty)

        fixture.transport.simulateNotificationStateChanged(peripheralID: flexID, isNotifying: true)
        XCTAssertEqual(fixture.transport.writes, [expectedWrite(for: flexID, data: JBLProtocol.enableNotifications)])

        fixture.scheduler.advance(by: .milliseconds(999))
        XCTAssertEqual(fixture.transport.writes.count, 1)

        fixture.scheduler.advance(by: .milliseconds(1))
        XCTAssertEqual(
            fixture.transport.writes,
            [
                expectedWrite(for: flexID, data: JBLProtocol.enableNotifications),
                expectedWrite(for: flexID, data: JBLProtocol.queryBattery)
            ]
        )

        fixture.scheduler.advance(by: .seconds(600))
        XCTAssertEqual(fixture.transport.writes.count, 2)
    }

    func testValidNotificationProducesReadingWithClockAndIgnoresGarbage() async {
        let fixture = await makeFixture()
        defer { fixture.recorder.cancel() }
        let flexID = UUID()

        fixture.client.start()
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.completeHandshake(for: flexID)
        fixture.scheduler.advance(by: .seconds(1))

        let firstTime = fixture.scheduler.now
        fixture.transport.simulateNotification(peripheralID: flexID, data: Self.flexFrame40)
        fixture.transport.simulateNotification(peripheralID: flexID, data: Data([0xAA, 0x9B, 0x02, 0x01, 0x01]))
        fixture.transport.simulateNotification(peripheralID: flexID, data: Data([0x00, 0xFF, 0x12]))
        fixture.transport.simulateNotification(
            peripheralID: flexID,
            characteristicUUID: JBLProtocol.writeCharacteristic,
            data: Self.flexFrame30
        )

        fixture.scheduler.advance(by: .seconds(120))
        let secondTime = fixture.scheduler.now
        fixture.transport.simulateNotification(peripheralID: flexID, data: Self.flexFrame30)
        await fixture.recorder.drain()

        XCTAssertEqual(
            fixture.recorder.events,
            [
                .discovered(peripheralID: flexID, name: Self.flexName),
                .reading(expectedReading(for: flexID, left: 40, receivedAt: firstTime)),
                .reading(expectedReading(for: flexID, left: 30, receivedAt: secondTime))
            ]
        )
    }

    func testRequestBatteryRewritesOnlyQueryWhenReadyAndIgnoresOtherwise() async {
        let fixture = await makeFixture()
        defer { fixture.recorder.cancel() }
        let flexID = UUID()

        fixture.client.start()
        fixture.client.requestBattery(for: UUID())

        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.simulateConnected(peripheralID: flexID)
        fixture.client.requestBattery(for: flexID)
        XCTAssertTrue(fixture.transport.writes.isEmpty)

        fixture.transport.simulateServicesDiscovered(peripheralID: flexID)
        fixture.transport.simulateCharacteristicsDiscovered(peripheralID: flexID)
        fixture.transport.simulateNotificationStateChanged(peripheralID: flexID, isNotifying: true)
        fixture.scheduler.advance(by: .seconds(1))
        XCTAssertEqual(fixture.transport.writes.count, 2)

        fixture.client.requestBattery(for: flexID)
        XCTAssertEqual(fixture.transport.writes.count, 3)
        XCTAssertEqual(fixture.transport.writes.last, expectedWrite(for: flexID, data: JBLProtocol.queryBattery))

        fixture.transport.simulateDisconnected(peripheralID: flexID)
        fixture.client.requestBattery(for: flexID)
        XCTAssertEqual(fixture.transport.writes.count, 3)
    }

    func testDisconnectEmitsEventAndReconnectsWithExponentialBackoffAndResetsOnReconnect() async {
        let fixture = await makeFixture()
        defer { fixture.recorder.cancel() }
        let flexID = UUID()

        fixture.client.start()
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.completeHandshake(for: flexID)

        // Desconectar antes de completar 1 s cancela o `queryBattery` inicial pendente.
        fixture.scheduler.advance(by: .milliseconds(500))
        fixture.transport.simulateDisconnected(peripheralID: flexID)
        await fixture.recorder.drain()

        XCTAssertEqual(
            fixture.recorder.events,
            [.discovered(peripheralID: flexID, name: Self.flexName), .disconnected(peripheralID: flexID)]
        )

        // Novos anúncios durante o backoff não podem furar o atraso em laço apertado.
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        XCTAssertEqual(fixture.transport.connectedPeripherals.count, 1)

        let expectedBackoffSeconds = [2, 4, 8, 16, 32, 60, 60]
        var expectedConnects = 1
        for (index, seconds) in expectedBackoffSeconds.enumerated() {
            fixture.scheduler.advance(by: .milliseconds(Int64(seconds) * 1_000 - 1))
            XCTAssertEqual(fixture.transport.connectedPeripherals.count, expectedConnects)
            fixture.scheduler.advance(by: .milliseconds(1))
            expectedConnects += 1
            XCTAssertEqual(fixture.transport.connectedPeripherals.count, expectedConnects)
            XCTAssertEqual(fixture.transport.writes.count, 1)
            if index < expectedBackoffSeconds.count - 1 {
                fixture.transport.simulateFailedToConnect(peripheralID: flexID)
            }
        }

        // Reconexão bem-sucedida zera o backoff de volta para 2 s.
        fixture.transport.simulateConnected(peripheralID: flexID)
        fixture.transport.simulateDisconnected(peripheralID: flexID)
        fixture.scheduler.advance(by: .milliseconds(1_999))
        XCTAssertEqual(fixture.transport.connectedPeripherals.count, expectedConnects)
        fixture.scheduler.advance(by: .milliseconds(1))
        XCTAssertEqual(fixture.transport.connectedPeripherals.count, expectedConnects + 1)
    }

    func testStopCancelsEverythingFinishesStreamAndStartAfterStopWorks() async {
        let fixture = await makeFixture()
        let flexID = UUID()
        let tuneID = UUID()

        fixture.client.start()
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.completeHandshake(for: flexID)
        fixture.transport.simulateDiscovered(peripheralID: tuneID, name: Self.tuneName)
        fixture.transport.simulateConnected(peripheralID: tuneID)
        fixture.transport.simulateDisconnected(peripheralID: tuneID)
        XCTAssertEqual(fixture.scheduler.activeTimerCount, 2)

        fixture.client.stop()
        await fixture.recorder.waitUntilFinished()

        XCTAssertTrue(fixture.recorder.isFinished)
        XCTAssertEqual(fixture.transport.stopScanningCount, 1)
        XCTAssertEqual(fixture.transport.disconnectedPeripherals, [flexID])
        XCTAssertEqual(fixture.transport.deactivateCount, 1)
        XCTAssertEqual(fixture.scheduler.activeTimerCount, 0)

        fixture.scheduler.advance(by: .seconds(60))
        XCTAssertEqual(fixture.transport.writes.count, 1)
        XCTAssertEqual(fixture.transport.connectedPeripherals.count, 2)

        let secondRecorder = JBLLinkEventRecorder(stream: fixture.client.events)
        defer { secondRecorder.cancel() }
        await secondRecorder.drain()

        fixture.client.start()
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.completeHandshake(for: flexID)
        fixture.scheduler.advance(by: .seconds(1))
        fixture.transport.simulateNotification(peripheralID: flexID, data: Self.flexFrame40)
        await secondRecorder.drain()

        XCTAssertEqual(fixture.transport.writes.count, 3)
        XCTAssertEqual(secondRecorder.events.count, 2)
    }

    func testPoweredOffMidConnectionCancelsTimersAndRecoversWithoutDuplicateDiscovery() async {
        let fixture = await makeFixture()
        defer { fixture.recorder.cancel() }
        let flexID = UUID()

        fixture.client.start()
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        fixture.transport.completeHandshake(for: flexID)
        XCTAssertEqual(fixture.scheduler.activeTimerCount, 1)

        fixture.transport.simulateState(.poweredOff)
        await fixture.recorder.drain()

        XCTAssertEqual(fixture.scheduler.activeTimerCount, 0)
        XCTAssertEqual(
            fixture.recorder.events,
            [.discovered(peripheralID: flexID, name: Self.flexName), .disconnected(peripheralID: flexID)]
        )

        fixture.transport.simulateState(.poweredOn)
        fixture.transport.simulateDiscovered(peripheralID: flexID, name: Self.flexName)
        await fixture.recorder.drain()

        XCTAssertEqual(fixture.transport.connectedPeripherals, [flexID, flexID])
        XCTAssertEqual(fixture.recorder.events.count, 2)
    }

    func testNoArgumentInitializerIsAvailableAndInertBeforeStart() {
        let client = JBLBLEClient()
        client.requestBattery(for: UUID())
        client.stop()
    }
}

private extension JBLBLEClientTests {
    static func fakeParse(_ data: Data) -> [BatteryComponent]? {
        switch data {
        case flexFrame40:
            flexComponents(left: 40)
        case flexFrame30:
            flexComponents(left: 30)
        default:
            nil
        }
    }

    static func flexComponents(left: Int) -> [BatteryComponent] {
        [
            BatteryComponent(kind: .left, percent: left, isCharging: false),
            BatteryComponent(kind: .right, percent: 80, isCharging: false),
            BatteryComponent(kind: .case, percent: 90, isCharging: false)
        ]
    }

    func makeFixture(initialState: CBManagerState = .poweredOn) async -> JBLClientFixture {
        let transport = FakeJBLBLETransport(state: initialState)
        let scheduler = FakeJBLBLEScheduler()
        let client = JBLBLEClient(
            transport: transport,
            parse: Self.fakeParse,
            now: { scheduler.now },
            scheduler: scheduler
        )
        let recorder = JBLLinkEventRecorder(stream: client.events)
        await recorder.drain()
        return JBLClientFixture(transport: transport, scheduler: scheduler, client: client, recorder: recorder)
    }

    func expectedWrite(for peripheralID: UUID, data: Data) -> FakeJBLBLETransport.WriteCall {
        FakeJBLBLETransport.WriteCall(
            peripheralID: peripheralID,
            characteristicUUID: JBLProtocol.writeCharacteristic,
            data: data,
            type: .withResponse
        )
    }

    func expectedReading(for peripheralID: UUID, left: Int, receivedAt: Date) -> JBLReading {
        JBLReading(
            peripheralID: peripheralID,
            name: Self.flexName,
            batteries: Self.flexComponents(left: left),
            receivedAt: receivedAt
        )
    }
}
