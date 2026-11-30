import Foundation

/// Traz para o BudDock os dados do app antigo (QCYBattery, outro bundle id e outra pasta em Application Support).
/// Copia em vez de mover: o app antigo pode seguir instalado e não perde nada. Roda uma vez por instalação.
enum LegacyMigration {
    static let legacyBundleID = "com.lucasstop.QCYBattery"
    static let doneKey = "migration.fromQCYBattery.done"
    private static let preferencesPrefix = "preferences."

    /// Copia as chaves `preferences.*` do domínio antigo, sem sobrescrever o que o BudDock já gravou.
    static func migratePreferences(from legacyDomain: [String: Any]?, into defaults: UserDefaults) {
        guard !defaults.bool(forKey: doneKey) else { return }
        defaults.set(true, forKey: doneKey)
        guard let legacyDomain else { return }
        for (key, value) in legacyDomain where key.hasPrefix(preferencesPrefix) {
            if defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
    }

    /// Copia `macros.json` da pasta antiga quando a nova ainda não tem o arquivo.
    @discardableResult
    static func migrateMacros(from legacyFile: URL, to newFile: URL, fileManager: FileManager = .default) -> Bool {
        guard fileManager.fileExists(atPath: legacyFile.path),
              !fileManager.fileExists(atPath: newFile.path) else { return false }
        do {
            try fileManager.createDirectory(
                at: newFile.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try fileManager.copyItem(at: legacyFile, to: newFile)
            return true
        } catch {
            return false
        }
    }

    /// Ponto de entrada do app: precisa rodar antes de qualquer leitura das preferências ou das macros.
    @MainActor static func runAtLaunch(defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        migratePreferences(from: defaults.persistentDomain(forName: legacyBundleID), into: defaults)
        let newFile = MacroStore.defaultFileURL(fileManager: fileManager)
        let legacyFile = newFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("QCYBattery", isDirectory: true)
            .appendingPathComponent(newFile.lastPathComponent, isDirectory: false)
        migrateMacros(from: legacyFile, to: newFile, fileManager: fileManager)
    }
}
