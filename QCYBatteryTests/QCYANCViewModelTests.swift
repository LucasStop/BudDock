import QCYKit
import XCTest
@testable import QCYBattery

private final class ANCFakeLink: QCYLink, @unchecked Sendable {
    var onState: (@Sendable (QCYState) -> Void)?
    var onAdvertisement: (@Sendable (QCYAdvertisement) -> Void)?
    var onReady: (@Sendable () -> Void)?
    var onDisconnect: (@Sendable () -> Void)?
    private(set) var sent: [QCYPacket] = []

    func start() {}
    func stop() {}
    func refresh() {}
    func refreshKeyMap() {}
    func send(_ packet: QCYPacket) { sent.append(packet) }
    func setKeyFunction(_ function: QCYKeyFunction, for gesture: QCYGesture) {}
}

@MainActor
final class QCYANCViewModelTests: XCTestCase {
    private func makeModel(readOnly: Bool = false, writeTimeout: Duration = .seconds(5))
    -> (QCYViewModel, ANCFakeLink) {
        let link = ANCFakeLink()
        return (QCYViewModel(link: link, isReadOnly: readOnly, writeTimeout: writeTimeout), link)
    }

    private func state(scene: QCYANScene) -> QCYState {
        var state = QCYState()
        state.left = QCYBatteryLevel(raw: 90)
        state.right = QCYBatteryLevel(raw: 91)
        state.ancScene = scene
        return state
    }

    private func flush() async { try? await Task.sleep(for: .milliseconds(30)) }

    func testANCSubModesDepthLevelsAndSceneMemory() async {
        let (model, link) = makeModel()
        link.onState?(state(scene: .ancAdaptive))
        await flush()

        model.choose(ancSubMode: .indoor)
        XCTAssertEqual(link.sent.last, .anc(.indoor, level: 3))
        XCTAssertEqual(model.pending, .ancSubMode(.indoor))
        XCTAssertEqual(model.ancSubMode, .indoor)
        XCTAssertEqual(model.ancLevel, 3)

        link.onState?(state(scene: .anc(.indoor, level: 3)))
        await flush()
        XCTAssertNil(model.pending)

        model.setANCLevel(2)
        XCTAssertEqual(link.sent.last, .anc(.indoor, level: 2))
        XCTAssertEqual(model.pending, .ancLevel(2))
        XCTAssertEqual(model.ancLevel, 2)

        link.onState?(state(scene: .anc(.indoor, level: 2)))
        await flush()
        XCTAssertNil(model.pending)

        model.select(.normal)
        link.onState?(state(scene: .normal))
        await flush()

        model.select(.anc)
        XCTAssertEqual(link.sent.last, .anc(.indoor, level: 2))
        link.onState?(state(scene: .anc(.indoor, level: 2)))
        await flush()

        model.choose(ancSubMode: .antiWind)
        XCTAssertEqual(link.sent.last, .ancAntiWind())
        link.onState?(state(scene: .ancAntiWind))
        await flush()
        XCTAssertNil(model.ancLevel)
        let sentCount = link.sent.count
        model.setANCLevel(1)
        XCTAssertEqual(link.sent.count, sentCount)
    }

    func testTransparencyLevelWritesClampsAndPreservesAcrossModeSwitch() async {
        let (model, link) = makeModel()
        link.onState?(state(scene: .transparency(level: 4)))
        await flush()
        XCTAssertTrue(model.isTransparencyLevelAvailable)
        XCTAssertEqual(model.transparencyLevel, 4)

        model.setTransparencyLevel(9)
        XCTAssertEqual(link.sent.last, .transparency(level: 6))
        XCTAssertEqual(model.pending, .transparencyLevel(6))
        XCTAssertEqual(model.transparencyLevel, 6)

        link.onState?(state(scene: .transparency(level: 6)))
        await flush()
        XCTAssertNil(model.pending)

        model.select(.normal)
        link.onState?(state(scene: .normal))
        await flush()

        model.select(.transparency)
        XCTAssertEqual(link.sent.last, .transparency(level: 6))
    }

    func testTransparencyLevelBlockedWhenVocalBoostIsOnOrReadOnly() async {
        let (model, link) = makeModel()
        link.onState?(state(scene: .transparencyVocal))
        await flush()
        XCTAssertFalse(model.isTransparencyLevelAvailable)
        model.setTransparencyLevel(2)
        XCTAssertTrue(link.sent.isEmpty)

        let (roModel, roLink) = makeModel(readOnly: true)
        roLink.onState?(state(scene: .anc(.noisy, level: 2)))
        await flush()
        roModel.choose(ancSubMode: .commuting)
        roModel.setANCLevel(3)
        XCTAssertTrue(roLink.sent.isEmpty)
    }
}
