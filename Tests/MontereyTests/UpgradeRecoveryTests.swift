import XCTest
import Foundation
@testable import Olaz

final class UpgradeRecoveryTests: XCTestCase {
    private func root() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("olaz-upgrade-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func runtime(_ name: String, at root: URL, version: String) throws -> URL {
        let folder = root.appendingPathComponent(name)
        let resources = folder.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try (["CFBundleShortVersionString": version] as NSDictionary).write(to: folder.appendingPathComponent("Contents/Info.plist"))
        try Data("fixture asar".utf8).write(to: resources.appendingPathComponent("app.asar"))
        let helper = ZaloRuntime.helper("ZaloCall", in: folder)
        try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("fixture helper".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        return folder
    }

    func testCrashBetweenRenamesRestoresBackupBeforeClearingWork() throws {
        let root = try root()
        _ = try runtime("current.previous", at: root, version: "26.9.10")
        let work = root.appendingPathComponent("work/staging-interrupted")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        ZaloRuntime.prepareForLaunch(root: root)
        XCTAssertEqual(ZaloRuntime.version(of: root.appendingPathComponent("current")), "26.9.10")
        XCTAssertFalse(FileManager.default.fileExists(atPath: work.path))
    }

    func testCrashAfterPromotionKeepsNewVersionAndRemovesBackup() throws {
        let root = try root()
        _ = try runtime("current.previous", at: root, version: "26.9.10")
        let current = try runtime("current", at: root, version: "26.10.20")
        ZaloRuntime.prepareForLaunch(root: root)
        ZaloRuntime.prepareForLaunch(root: root) // recovery is idempotent
        XCTAssertEqual(ZaloRuntime.version(of: current), "26.10.20")
        XCTAssertFalse(FileManager.default.fileExists(atPath: current.appendingPathExtension("previous").path))
    }

    func testIncompleteCurrentIsRecoveredThenPreparedUpgradeIsApplied() throws {
        let root = try root()
        _ = try runtime("current.previous", at: root, version: "26.9.10")
        _ = try runtime("pending", at: root, version: "26.10.20")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("current/Contents"), withIntermediateDirectories: true)
        ZaloRuntime.prepareForLaunch(root: root)
        XCTAssertEqual(ZaloRuntime.version(of: root.appendingPathComponent("current")), "26.10.20")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("current.previous").path))
    }

    func testLegacyRetiredRuntimeSurvivesWorkCleanup() throws {
        let root = try root()
        _ = try runtime("work/retired-interrupted", at: root, version: "26.9.10")
        ZaloRuntime.prepareForLaunch(root: root)
        XCTAssertEqual(ZaloRuntime.version(of: root.appendingPathComponent("current")), "26.9.10")
    }

    func testInterruptedPreparationRestoresPreviousPendingUpgrade() throws {
        let root = try root()
        _ = try runtime("current", at: root, version: "26.9.10")
        _ = try runtime("pending.previous", at: root, version: "26.10.20")
        ZaloRuntime.prepareForLaunch(root: root)
        XCTAssertEqual(ZaloRuntime.version(of: root.appendingPathComponent("current")), "26.10.20")
    }

    func testIncompletePreparedRuntimeNeverReplacesCurrent() throws {
        let root = try root()
        let current = try runtime("current", at: root, version: "26.9.10")
        let prepared = root.appendingPathComponent("partial")
        try FileManager.default.createDirectory(at: prepared, withIntermediateDirectories: true)
        XCTAssertThrowsError(try ZaloRuntime.replaceRuntime(at: current, with: prepared))
        XCTAssertEqual(ZaloRuntime.version(of: current), "26.9.10")
    }

    func testUpgradeLeavesSessionAndDataUntouched() throws {
        let profile = try root()
        let root = profile.appendingPathComponent("ZaloRuntime")
        let database = profile.appendingPathComponent("ZaloData/sqlite/_production/account/messages")
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        let history = Data("existing history".utf8)
        try history.write(to: database)
        let session = profile.appendingPathComponent("session.fixture")
        let cookie = Data("existing session".utf8)
        try cookie.write(to: session)
        _ = try runtime("current", at: root, version: "26.9.10")
        _ = try runtime("pending", at: root, version: "26.10.20")
        ZaloRuntime.prepareForLaunch(root: root)
        XCTAssertEqual(try Data(contentsOf: database), history)
        XCTAssertEqual(try Data(contentsOf: session), cookie)
    }
}

@MainActor
final class StorageUpgradeTests: XCTestCase {
    private func platform() throws -> ZaloPlatform {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("olaz-storage-\(UUID())")
        let platform = ZaloPlatform(appVersion: "26.10.20", userData: root)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return platform
    }

    func testFreshInstallChoosesSQLiteAndPersistsAcrossRelaunch() throws {
        let p = try platform()
        XCTAssertEqual(ZaloMainProcess.chooseStorage(platform: p, environment: [:]), .sqlite)
        let reopened = ZaloPlatform(appVersion: "27.1.1", userData: p.userData)
        XCTAssertEqual(ZaloMainProcess.chooseStorage(platform: reopened, environment: [:]), .sqlite)
    }

    func testExistingIndexedDBProfileKeepsItsBackendAndConfiguration() throws {
        let p = try platform()
        try p.writeStore("database-config", ["account-adp-st": 2, "unrelated": "keep"])
        let original = try Data(contentsOf: p.storeURL("database-config"))
        XCTAssertEqual(ZaloMainProcess.chooseStorage(platform: p, environment: [:]), .indexedDB)
        XCTAssertEqual(try Data(contentsOf: p.storeURL("database-config")), original)
        XCTAssertEqual(ZaloMainProcess.chooseStorage(platform: p, environment: [:]), .indexedDB)
    }

    func testRunOverrideDoesNotPersistAndInvalidOverrideUsesSavedChoice() throws {
        let p = try platform()
        try p.writeStore("olaz-storage", ["backend": "idb"])
        XCTAssertEqual(ZaloMainProcess.chooseStorage(platform: p, environment: ["OLAZ_STORAGE": "sqlite"]), .sqlite)
        XCTAssertEqual(ZaloMainProcess.chooseStorage(platform: p, environment: ["OLAZ_STORAGE": "invalid"]), .indexedDB)
        XCTAssertEqual(p.readStore("olaz-storage")["backend"] as? String, "idb")
    }

    func testSwitchClearsMigrationFlagsButPreservesOtherSettingsAndHistory() throws {
        let p = try platform()
        try p.writeStore("olaz-storage", ["backend": "idb"])
        try p.writeStore("database-config", ["account-adp-st": 2, "account-upgradeRequired": true, "unrelated": "keep"])
        let history = p.userData.appendingPathComponent("legacy-history.fixture")
        try Data("history".utf8).write(to: history)
        let main = ZaloMainProcess(platform: p)
        try main.switchStorage(.sqlite, environment: [:])
        XCTAssertEqual(ZaloMainProcess.chooseStorage(platform: p, environment: [:]), .sqlite)
        XCTAssertEqual(p.readStore("database-config").count, 1)
        XCTAssertEqual(p.readStore("database-config")["unrelated"] as? String, "keep")
        XCTAssertEqual(try String(contentsOf: history), "history")
    }

    func testSwitchRefusesConflictingEnvironmentBeforeChangingStores() throws {
        let p = try platform()
        try p.writeStore("olaz-storage", ["backend": "idb"])
        let main = ZaloMainProcess(platform: p)
        XCTAssertThrowsError(try main.switchStorage(.sqlite, environment: ["OLAZ_STORAGE": "idb"]))
        XCTAssertEqual(p.readStore("olaz-storage")["backend"] as? String, "idb")
    }

    func testSwitchSurfacesWriteFailureAndKeepsBackend() throws {
        let p = try platform()
        try p.writeStore("olaz-storage", ["backend": "idb"])
        let main = ZaloMainProcess(platform: p)
        try FileManager.default.createDirectory(at: p.storeURL("database-config"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try main.switchStorage(.sqlite, environment: [:]))
        XCTAssertEqual(p.readStore("olaz-storage")["backend"] as? String, "idb")
    }

    func testSQLiteHistoryPersistsAfterClosingAndReopeningHost() async throws {
        let p = try platform()
        let dbRoot = p.userData.appendingPathComponent("sqlite/_production")
        let host = SQLiteHost(root: dbRoot)
        _ = try await host.run("account/messages", .init(query: "CREATE TABLE messages (id TEXT PRIMARY KEY, text TEXT)", params: []))
        _ = try await host.run("account/messages", .init(query: "INSERT INTO messages VALUES (?, ?)", params: ["m1", "Xin chào 😀"]))
        await host.closeAll()
        let reopened = SQLiteHost(root: dbRoot)
        let row = try await reopened.get("account/messages", .init(query: "SELECT text FROM messages WHERE id = ?", params: ["m1"]))
        XCTAssertEqual(row?["text"] as? String, "Xin chào 😀")
        await reopened.closeAll()
    }
}
