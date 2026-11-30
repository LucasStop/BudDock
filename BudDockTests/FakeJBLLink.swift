import Foundation
@testable import BudDock

/// Fake do `JBLLink` para os testes do adaptador e do discovery: o teste empurra eventos, nada toca o Bluetooth.
@MainActor
final class FakeJBLLink: JBLLink {
    let events: AsyncStream<JBLLinkEvent>
    private let continuation: AsyncStream<JBLLinkEvent>.Continuation
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var requested: [UUID] = []

    init() {
        (events, continuation) = AsyncStream<JBLLinkEvent>.makeStream()
    }

    func start() { startCount += 1 }
    func stop() { stopCount += 1 }
    func requestBattery(for peripheralID: UUID) { requested.append(peripheralID) }

    func emit(_ event: JBLLinkEvent) { continuation.yield(event) }
}
