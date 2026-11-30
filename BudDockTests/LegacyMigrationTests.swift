import XCTest
@testable import BudDock

final class LegacyMigrationTests: XCTestCase {
    private var suiteName = ""
    private var defaults = UserDefaults.standard
    private var directory = URL(fileURLWithPath: "/")

    override func setUp() {
        super.setUp()
        suiteName = "com.lucasstop.BudDockTests.migration.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName) ?? .standard
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LegacyMigrationTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func makeParent(of file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    func testCopiesOnlyPreferencesKeysFromLegacyDomain() {
        let legacy: [String: Any] = [
            "preferences.showInMenuBar": false,
            "preferences.lowBatteryAlert": false,
            "NSWindow Frame main": "ignored"
        ]
        LegacyMigration.migratePreferences(from: legacy, into: defaults)

        XCTAssertEqual(defaults.object(forKey: "preferences.showInMenuBar") as? Bool, false)
        XCTAssertEqual(defaults.object(forKey: "preferences.lowBatteryAlert") as? Bool, false)
        XCTAssertNil(defaults.object(forKey: "NSWindow Frame main"))
    }

    func testDoesNotOverwriteValuesAlreadyInNewDomain() {
        defaults.set(true, forKey: "preferences.showInMenuBar")
        LegacyMigration.migratePreferences(from: ["preferences.showInMenuBar": false], into: defaults)
        XCTAssertEqual(defaults.object(forKey: "preferences.showInMenuBar") as? Bool, true)
    }

    func testRunsOnlyOnce() {
        LegacyMigration.migratePreferences(from: ["preferences.showInDock": false], into: defaults)
        defaults.set(true, forKey: "preferences.showInDock")
        LegacyMigration.migratePreferences(from: ["preferences.showInDock": false], into: defaults)
        XCTAssertEqual(defaults.object(forKey: "preferences.showInDock") as? Bool, true)
    }

    func testMissingLegacyDomainJustMarksDone() {
        LegacyMigration.migratePreferences(from: nil, into: defaults)
        XCTAssertTrue(defaults.bool(forKey: LegacyMigration.doneKey))
    }

    func testCopiesMacrosAndKeepsLegacyFile() throws {
        let legacy = directory.appendingPathComponent("QCYBattery/macros.json")
        let new = directory.appendingPathComponent("BudDock/macros.json")
        try makeParent(of: legacy)
        try Data("{\"version\":1,\"macros\":[]}".utf8).write(to: legacy)

        XCTAssertTrue(LegacyMigration.migrateMacros(from: legacy, to: new))
        XCTAssertEqual(try Data(contentsOf: new), try Data(contentsOf: legacy))
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacy.path))
    }

    func testDoesNotOverwriteExistingMacros() throws {
        let legacy = directory.appendingPathComponent("QCYBattery/macros.json")
        let new = directory.appendingPathComponent("BudDock/macros.json")
        try makeParent(of: legacy)
        try makeParent(of: new)
        try Data("old".utf8).write(to: legacy)
        try Data("new".utf8).write(to: new)

        XCTAssertFalse(LegacyMigration.migrateMacros(from: legacy, to: new))
        XCTAssertEqual(try String(contentsOf: new, encoding: .utf8), "new")
    }

    func testNoLegacyMacrosIsANoOp() {
        let legacy = directory.appendingPathComponent("QCYBattery/macros.json")
        let new = directory.appendingPathComponent("BudDock/macros.json")
        XCTAssertFalse(LegacyMigration.migrateMacros(from: legacy, to: new))
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.path))
    }
}
