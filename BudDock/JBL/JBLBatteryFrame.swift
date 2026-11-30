import Foundation

/// Decodifica o quadro de bateria `aa 25 <tamanho> 01 00 00 L R 00 CASO …` dos JBL.
enum JBLBatteryFrame {
    private static let header: UInt8 = 0xAA
    private static let batteryCommand: UInt8 = 0x25
    private static let reportOpcode: UInt8 = 0x01
    private static let headerSize = 3
    private static let minimumFrameLength = 10
    private static let leftOffset = 6
    private static let rightOffset = 7
    private static let caseOffset = 9
    private static let percentMask: UInt8 = 0x7F
    private static let chargingMask: UInt8 = 0x80
    private static let noReading: UInt8 = 0x7F

    /// Componentes com leitura válida (esquerdo, direito, estojo), ou `nil` se `data` não é um quadro de bateria.
    /// Bit 7 do byte = carregando; 7 bits baixos = porcentagem; `0x7F` ou 0% = sem leitura (fica de fora).
    static func parse(_ data: Data) -> [BatteryComponent]? {
        let bytes = Array(data)
        guard bytes.count >= minimumFrameLength,
              bytes[0] == header,
              bytes[1] == batteryCommand,
              bytes[3] == reportOpcode,
              bytes.count >= headerSize + Int(bytes[2]) else {
            return nil
        }

        let slots: [(BatteryComponent.Kind, Int)] = [
            (.left, leftOffset),
            (.right, rightOffset),
            (.case, caseOffset)
        ]
        return slots.compactMap { kind, offset in
            component(kind, from: bytes[offset])
        }
    }

    private static func component(_ kind: BatteryComponent.Kind, from byte: UInt8) -> BatteryComponent? {
        let percent = byte & percentMask
        guard percent != noReading, percent > 0, percent <= 100 else { return nil }
        return BatteryComponent(
            kind: kind,
            percent: Int(percent),
            isCharging: (byte & chargingMask) != 0
        )
    }
}
