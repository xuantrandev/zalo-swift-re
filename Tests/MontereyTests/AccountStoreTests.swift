import XCTest
@testable import Olaz

@MainActor
final class AccountStoreTests: XCTestCase {
    func testLegacyAccountPreservesOriginalDataAndGetsStableOrigin() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = AccountStore(root: root)
        XCTAssertEqual(store.activeID, "legacy")
        XCTAssertTrue(store.activeAccount.isLegacy)
        XCTAssertEqual(store.activeOriginHost, "local")
        XCTAssertEqual(store.activeDataURL, ZaloPlatform.defaultUserData)
        try? FileManager.default.removeItem(at: root)
    }

    func testNewAccountsHaveSeparatePersistentDataAndOrigins() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = AccountStore(root: root)
        let first = store.addAccount()
        let firstData = store.activeDataURL
        let firstOrigin = store.activeOriginHost
        let second = store.addAccount()
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertNotNil(UUID(uuidString: first.id))
        XCTAssertNotEqual(firstData, store.activeDataURL)
        XCTAssertNotEqual(firstOrigin, store.activeOriginHost)
        XCTAssertTrue(firstOrigin.hasPrefix("account-"))
        XCTAssertEqual(store.accounts.count, 3)
        try? FileManager.default.removeItem(at: root)
    }

    func testRegistryRestoresActiveAccountAndMetadata() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = AccountStore(root: root)
        let account = store.addAccount()
        store.updateActive(userId: "12345", name: "Test account", avatar: nil)
        let restored = AccountStore(root: root)
        XCTAssertEqual(restored.activeID, account.id)
        XCTAssertEqual(restored.activeAccount.userId, "12345")
        XCTAssertEqual(restored.activeAccount.displayName, "Test account")
        try? FileManager.default.removeItem(at: root)
    }

    func testCookiesAreStoredPerAccount() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = AccountStore(root: root)
        let account = store.addAccount()
        let cookie = HTTPCookie(properties: [
            .domain: ".zalo.me", .path: "/", .name: "zpw_sek", .value: "session-value",
            .secure: "TRUE", .expires: Date(timeIntervalSince1970: 2_000_000_000),
        ])!
        store.saveCookies([cookie])
        let restored = store.loadCookies()
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored.first?.name, "zpw_sek")
        XCTAssertEqual(restored.first?.value, "session-value")
        XCTAssertEqual(restored.first?.domain, ".zalo.me")
        XCTAssertEqual(restored.first?.expiresDate, cookie.expiresDate)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("accounts/\(account.id)/cookies.json").path))
        try? FileManager.default.removeItem(at: root)
    }

    func testRemoveDeletesOnlyInactiveNonLegacyAccount() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = AccountStore(root: root)
        let account = store.addAccount()
        let accountDir = root.appendingPathComponent("accounts/\(account.id)")
        try? FileManager.default.createDirectory(at: accountDir, withIntermediateDirectories: true)
        store.activate("legacy")
        store.remove(account.id)
        XCTAssertFalse(store.accounts.contains { $0.id == account.id })
        XCTAssertFalse(FileManager.default.fileExists(atPath: accountDir.path))
        store.remove("legacy")
        XCTAssertTrue(store.accounts.contains { $0.id == "legacy" })
        try? FileManager.default.removeItem(at: root)
    }
}
