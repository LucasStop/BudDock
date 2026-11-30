import Foundation

/// Uma leitura de bateria de um JBL, já decodificada.
struct JBLReading: Equatable, Sendable {
    let peripheralID: UUID
    let name: String
    let batteries: [BatteryComponent]
    let receivedAt: Date
}

/// O que o link BLE avisa ao resto do app.
enum JBLLinkEvent: Equatable, Sendable {
    case discovered(peripheralID: UUID, name: String)
    case reading(JBLReading)
    case disconnected(peripheralID: UUID)
}

/// Costura entre o app e o CoreBluetooth: o `JBLDevice` e o `JBLDiscovery` só falam com isto, o teste usa um fake.
@MainActor
protocol JBLLink: AnyObject {
    var events: AsyncStream<JBLLinkEvent> { get }
    /// Começa a procurar JBL (nome com prefixo `JBL`), conectar, assinar e consultar a bateria.
    func start()
    func stop()
    /// Pede uma leitura nova (escreve só `JBLProtocol.queryBattery`).
    func requestBattery(for peripheralID: UUID)
}
