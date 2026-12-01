import Foundation

/// Um app que está emitindo áudio. `bundleID` é do app dono (helpers como `com.google.Chrome.helper` já resolvidos);
/// `processObjectIDs` são os `AudioObjectID` dos processos de áudio que o tap deve cobrir.
struct AppAudioApp: Identifiable, Equatable, Sendable {
    let bundleID: String
    let name: String
    let processObjectIDs: [UInt32]
    var id: String { bundleID }
}

/// Ajuste de um app: ganho linear 0...2 (acima de 1 é boost, com limitador) e mudo. 1 e `false` não mexem no som.
struct AppAudioSetting: Equatable, Codable, Sendable {
    static let maxGain: Float = 2
    var gain: Float = 1
    var isMuted = false

    var isNeutral: Bool { gain == 1 && !isMuted }
}

/// A permissão "Gravação de Áudio do Sistema" não tem API de consulta: vem do resultado de um probe do tap.
enum AppAudioPermission: Equatable, Sendable {
    case unknown
    case granted
    case denied
}

/// Descobre os apps que estão tocando. Isolado do CoreAudio real para os testes usarem um fake.
protocol AppAudioSource: Sendable {
    func activeApps() -> [AppAudioApp]
    /// Apps abertos que podem tocar (sem processo de áudio ainda); `processObjectIDs` vem vazio.
    func openApps() -> [AppAudioApp]
    func startObserving(_ onChange: @escaping @Sendable () -> Void)
    func stopObserving()
}

extension AppAudioSource {
    func openApps() -> [AppAudioApp] { [] }
}

/// Aplica o ajuste na saída: cria, atualiza e destrói os taps. Só o `AppAudioModel` conversa com isto.
@MainActor
protocol AppAudioControlling: AnyObject {
    var permission: AppAudioPermission { get }
    /// Aplica o ajuste ao app; ajuste neutro destrói o tap (o app volta a tocar direto).
    func apply(_ setting: AppAudioSetting, to app: AppAudioApp)
    /// Destrói o tap do app e devolve o som a ele.
    func release(bundleID: String)
    func releaseAll()
    /// Apaga aggregates e taps `BudDock-Tap-*` que sobraram de uma sessão anterior.
    func cleanupOrphans()
}
