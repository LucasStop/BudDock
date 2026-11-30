import Foundation

/// Decodifica o quadro de bateria `aa 25 <tamanho> 01 00 00 L R 00 CASO …` dos JBL.
/// Contrato da fase 3d: a implementação entra no worker W7.
enum JBLBatteryFrame {
    /// Componentes com leitura válida (esquerdo, direito, estojo), ou `nil` se `data` não é um quadro de bateria.
    /// Bit 7 do byte = carregando; 7 bits baixos = porcentagem; `0x7F` ou 0% = sem leitura (fica de fora).
    static func parse(_ data: Data) -> [BatteryComponent]? {
        nil
    }
}
