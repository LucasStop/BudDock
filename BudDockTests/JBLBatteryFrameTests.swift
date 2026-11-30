import XCTest
@testable import BudDock

final class JBLBatteryFrameTests: XCTestCase {
    private func data(hex: String) -> Data {
        let chars = Array(hex)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(chars.count / 2)
        var index = 0
        while index + 1 < chars.count {
            let pair = String(chars[index...(index + 1)])
            if let byte = UInt8(pair, radix: 16) {
                bytes.append(byte)
            }
            index += 2
        }
        return Data(bytes)
    }

    private func part(_ kind: BatteryComponent.Kind, _ percent: Int, charging: Bool = false) -> BatteryComponent {
        BatteryComponent(kind: kind, percent: percent, isCharging: charging)
    }

    func testParsesFirstLiveTuneFlexFixture() {
        let frame = data(hex: "aa250d0100002850005a900e840f6410")
        XCTAssertEqual(
            JBLBatteryFrame.parse(frame),
            [part(.left, 40), part(.right, 80), part(.case, 90)]
        )
    }

    func testParsesSecondLiveTuneFlexFixture() {
        let frame = data(hex: "aa250d0100001e50005a440e840f6410")
        XCTAssertEqual(
            JBLBatteryFrame.parse(frame),
            [part(.left, 30), part(.right, 80), part(.case, 90)]
        )
    }

    func testParsesTune230NCPublicDocExample() {
        // Exemplo vindo da documentação aberta (ncr/omarchy-headphones PROTOCOL.md), não medido ao vivo.
        let frame = data(hex: "aa250d0100000a1e004e100e780ecc0c")
        XCTAssertEqual(
            JBLBatteryFrame.parse(frame),
            [part(.left, 10), part(.right, 30), part(.case, 78)]
        )
    }

    func testDecodesChargingBit() {
        let frame = data(hex: "aa250d010000a85000da900e840f6410")
        XCTAssertEqual(
            JBLBatteryFrame.parse(frame),
            [part(.left, 40, charging: true), part(.right, 80), part(.case, 90, charging: true)]
        )
    }

    func testOmitsNoReadingSentinel7F() {
        let frame = data(hex: "aa250d0100007f50005a900e840f6410")
        XCTAssertEqual(
            JBLBatteryFrame.parse(frame),
            [part(.right, 80), part(.case, 90)]
        )
    }

    func testOmitsNoReadingSentinelWithChargingBitFF() {
        let frame = data(hex: "aa250d010000ff50005a900e840f6410")
        XCTAssertEqual(
            JBLBatteryFrame.parse(frame),
            [part(.right, 80), part(.case, 90)]
        )
    }

    func testOmitsZeroPercentReadings() {
        let frame = data(hex: "aa250d0100000080005a900e840f6410")
        XCTAssertEqual(
            JBLBatteryFrame.parse(frame),
            [part(.case, 90)]
        )
    }

    func testValidFrameWithNoReadableComponentsReturnsEmptyArray() {
        let frame = data(hex: "aa250d0100007fff0000900e840f6410")
        let result = JBLBatteryFrame.parse(frame)
        XCTAssertNotNil(result)
        XCTAssertEqual(result, [])
    }

    func testMinimalTenByteFrameWithoutVoltagesIsAccepted() {
        let frame = Data([0xAA, 0x25, 0x07, 0x01, 0x00, 0x00, 0x28, 0x50, 0x00, 0x5A])
        XCTAssertEqual(
            JBLBatteryFrame.parse(frame),
            [part(.left, 40), part(.right, 80), part(.case, 90)]
        )
    }

    func testRejectsShortFrames() {
        XCTAssertNil(JBLBatteryFrame.parse(Data()))
        XCTAssertNil(JBLBatteryFrame.parse(Data([0xAA])))
        XCTAssertNil(JBLBatteryFrame.parse(Data([0xAA, 0x25, 0x07, 0x01, 0x00, 0x00, 0x28, 0x50, 0x00])))
        // 10 bytes recebidos, mas o cabeçalho declara payload de 13 bytes (total esperado: 16).
        XCTAssertNil(JBLBatteryFrame.parse(Data([0xAA, 0x25, 0x0D, 0x01, 0x00, 0x00, 0x28, 0x50, 0x00, 0x5A])))
    }

    func testRejectsWrongCommand() {
        let frame = data(hex: "aa120d0100002850005a900e840f6410")
        XCTAssertNil(JBLBatteryFrame.parse(frame))
    }

    func testRejectsWrongOpcode() {
        let frame = data(hex: "aa250d0000002850005a900e840f6410")
        XCTAssertNil(JBLBatteryFrame.parse(frame))
    }

    func testRejectsWrongHeaderByte() {
        let frame = data(hex: "bb250d0100002850005a900e840f6410")
        XCTAssertNil(JBLBatteryFrame.parse(frame))
    }

    func testAcceptsSlicedDataWithNonZeroStartIndex() {
        let prefix = Data([0x00, 0x00])
        let payload = data(hex: "aa250d0100002850005a900e840f6410")
        let combined = prefix + payload
        let sliced = combined[2...]

        XCTAssertEqual(sliced.startIndex, 2)
        XCTAssertEqual(
            JBLBatteryFrame.parse(sliced),
            [part(.left, 40), part(.right, 80), part(.case, 90)]
        )
    }
}
