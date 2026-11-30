import CoreBluetooth
import Foundation

/// Constantes do canal BLE proprietário dos JBL (Tune Flex, Tune 230NC TWS), medidas no spike da fase 3c.
/// O quadro é `aa <cmd> <tamanho> <payload>`; a bateria é o `cmd 0x25`. Detalhes em `docs/produto/JBL.md`.
enum JBLProtocol {
    /// Serviço proprietário; a característica `…0001` notifica e a `…0002` recebe escrita.
    static var service: CBUUID { CBUUID(string: "65786365-6C70-6F69-6E74-2E636F6D0000") }
    static var notifyCharacteristic: CBUUID { CBUUID(string: "65786365-6C70-6F69-6E74-2E636F6D0001") }
    static var writeCharacteristic: CBUUID { CBUUID(string: "65786365-6C70-6F69-6E74-2E636F6D0002") }

    /// As duas únicas escritas do app: ligar notificações e pedir a bateria. Nada além disso.
    static let enableNotifications = Data([0xAA, 0x9B, 0x02, 0x01, 0x01])
    static let queryBattery = Data([0xAA, 0x25, 0x01, 0x00])

    /// Quanto tempo uma leitura vale: o nível só atualiza quando o fone anuncia ou é consultado.
    static let readingLifetime: TimeInterval = 5 * 60
    static let queryInterval: TimeInterval = 2 * 60
}
