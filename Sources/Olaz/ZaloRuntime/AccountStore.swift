import Foundation
import Combine
import WebKit

/// Persistent account identities and the storage locations associated with them.
@MainActor
final class AccountStore: ObservableObject {
    struct Account: Identifiable, Codable, Equatable {
        var id: String
        var userId: String?
        var displayName: String
        var avatar: String?
        var isLegacy: Bool = false
    }

    @Published private(set) var accounts: [Account] = []
    @Published private(set) var activeID: String
    let root: URL
    private let registryURL: URL

    init(root: URL = ZaloPlatform.defaultUserData.deletingLastPathComponent()) {
        self.root = root
        registryURL = root.appendingPathComponent("accounts.json")
        if let data = try? Data(contentsOf: registryURL),
           let saved = try? JSONDecoder().decode(Registry.self, from: data) {
            var seen = Set<String>()
            let valid = saved.accounts.filter { account in
                let safeID = account.isLegacy ? account.id == "legacy" : UUID(uuidString: account.id) != nil
                return safeID && seen.insert(account.id).inserted
            }
            if !valid.isEmpty {
                accounts = valid
                activeID = saved.activeID.flatMap { id in valid.contains { $0.id == id } ? id : nil } ?? valid[0].id
                persist()
                return
            }
            let legacy = Account(id: "legacy", userId: nil, displayName: "Tài khoản hiện tại", avatar: nil, isLegacy: true)
            accounts = [legacy]
            activeID = legacy.id
            persist()
        } else {
            // Keep the original Olaz storage intact and use WebKit's original default store.
            let legacy = Account(id: "legacy", userId: nil, displayName: "Tài khoản hiện tại", avatar: nil, isLegacy: true)
            accounts = [legacy]
            activeID = legacy.id
            persist()
        }
    }

    private struct Registry: Codable { var accounts: [Account]; var activeID: String? }
    private struct CookieRecord: Codable {
        var name: String
        var value: String
        var domain: String
        var path: String
        var expires: Date?
        var secure: Bool
        var httpOnly: Bool
    }
    var activeAccount: Account { accounts.first { $0.id == activeID } ?? accounts[0] }
    var activeDataURL: URL { activeAccount.isLegacy ? ZaloPlatform.defaultUserData : root.appendingPathComponent("accounts/\(activeID)/data", isDirectory: true) }
    var activeCookieURL: URL { root.appendingPathComponent("accounts/\(activeID)/cookies.json") }
    // Account-specific custom-scheme origins partition WebKit storage on Monterey, where named stores are unavailable.
    var activeWebsiteDataStore: WKWebsiteDataStore { .default() }
    var activeOriginHost: String { activeAccount.isLegacy ? "local" : "account-\(activeID.lowercased())" }

    @discardableResult func addAccount() -> Account {
        let account = Account(id: UUID().uuidString, userId: nil, displayName: "Tài khoản mới", avatar: nil)
        accounts.append(account)
        activate(account.id)
        return account
    }

    func activate(_ id: String) {
        guard accounts.contains(where: { $0.id == id }) else { return }
        activeID = id
        persist()
    }

    func updateActive(userId: String, name: String, avatar: String?) {
        guard let index = accounts.firstIndex(where: { $0.id == activeID }) else { return }
        accounts[index].userId = userId
        accounts[index].displayName = name.isEmpty ? "Người dùng Zalo" : name
        accounts[index].avatar = avatar
        persist()
    }

    func remove(_ id: String) {
        guard let account = accounts.first(where: { $0.id == id }), !account.isLegacy, id != activeID else { return }
        accounts.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: root.appendingPathComponent("accounts/\(id)", isDirectory: true))
        let origin = "zalo-app://account-\(id.lowercased())"
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { records in
            let owned = records.filter { $0.displayName == origin || $0.displayName.hasPrefix(origin + "/") || $0.displayName.contains("account-\(id.lowercased())") }
            store.removeData(ofTypes: types, for: owned) {}
        }
        persist()
    }

    func saveCookies(_ cookies: [HTTPCookie]) {
        let values = cookies.map { cookie in
            CookieRecord(name: cookie.name, value: cookie.value, domain: cookie.domain, path: cookie.path,
                         expires: cookie.expiresDate, secure: cookie.isSecure, httpOnly: cookie.isHTTPOnly)
        }
        try? FileManager.default.createDirectory(at: activeCookieURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(values) { try? data.write(to: activeCookieURL, options: .atomic) }
    }

    func loadCookies() -> [HTTPCookie] {
        guard let data = try? Data(contentsOf: activeCookieURL),
              let rows = try? JSONDecoder().decode([CookieRecord].self, from: data) else { return [] }
        return rows.compactMap { row in
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: row.name, .value: row.value, .domain: row.domain, .path: row.path,
                .secure: row.secure ? "TRUE" : "FALSE",
            ]
            if let expires = row.expires { properties[.expires] = expires }
            if row.httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            return HTTPCookie(properties: properties)
        }
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Registry(accounts: accounts, activeID: activeID)) {
            try? data.write(to: registryURL, options: .atomic)
        }
    }
}
