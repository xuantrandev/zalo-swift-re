import SwiftUI

struct MontereySettingsView: View {
    @EnvironmentObject private var engine: ZaloEngine
    @EnvironmentObject private var accountStore: AccountStore
    @State private var confirmSQLite = false
    @State private var accountToRemove: AccountStore.Account?
    @AppStorage(OlazPrefs.accent) private var accent = OlazAccent.blue
    @AppStorage(OlazPrefs.textSize) private var textSize = OlazTextSize.standard
    @AppStorage(OlazPrefs.wallpaper) private var wallpaper = ChatWallpaper.none
    @AppStorage(OlazPrefs.appIcon) private var appIcon = OlazAppIcon.c
    var body: some View {
        TabView {
            Form {
                Picker("Màu nhấn", selection: $accent) { ForEach(OlazAccent.allCases) { Text($0.title).tag($0) } }
                Picker("Cỡ chữ tin nhắn", selection: $textSize) { ForEach(OlazTextSize.allCases) { Text($0.title).tag($0) } }
                Picker("Hình nền trò chuyện", selection: $wallpaper) { ForEach(ChatWallpaper.allCases) { Text($0.title).tag($0) } }
                Picker("Biểu tượng ứng dụng", selection: $appIcon) { ForEach(OlazAppIcon.allCases) { Text($0.title).tag($0) } }
            }.padding(24).tabItem { Label("Giao diện", systemImage: "paintbrush") }
            ScrollView { Form { NotificationSettingsView() }.padding(24) }
                .tabItem { Label("Thông báo", systemImage: "bell") }
            Form { HiddenChatSettingsSection() }.padding(24).tabItem { Label("Riêng tư", systemImage: "lock") }
            Form {
                Section("Tài khoản Zalo") {
                    ForEach(accountStore.accounts) { account in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(account.displayName)
                                if account.id == accountStore.activeID { Text("Đang dùng").font(.caption).foregroundColor(.secondary) }
                            }
                            Spacer()
                            if account.id != accountStore.activeID {
                                Button("Chuyển") { engine.switchAccount(to: account.id) }
                                Button(role: .destructive) { accountToRemove = account } label: { Image(systemName: "trash") }
                                    .help("Xóa dữ liệu tài khoản khỏi Olaz")
                            }
                        }
                    }
                    Button("Thêm tài khoản…") { engine.addAccount() }
                }
                Section("Sao lưu & đồng bộ") {
                    Button("Đồng bộ từ điện thoại") { engine.startTransfer() }.disabled(!engine.canStartTransfer)
                    if let reason = engine.transferStartBlockedReason {
                        Text(ZaloEngine.transferBlockedText(reason)).font(.caption).foregroundColor(.secondary)
                    }
                }
                Section("Lưu trữ") {
                    Text(engine.storageBackend == .sqlite || engine.storageChangeNeedsRelaunch ? "SQLite" : "IndexedDB (WebKit)")
                    if engine.storageBackend == .indexedDB, !engine.storageChangeNeedsRelaunch {
                        Button("Chuyển sang SQLite…") { confirmSQLite = true }
                            .confirmationDialog("Chuyển sang SQLite?", isPresented: $confirmSQLite, titleVisibility: .visible) {
                                Button("Đăng xuất và chuyển", role: .destructive) { engine.switchToSQLite() }
                                Button("Hủy", role: .cancel) {}
                            } message: {
                                Text("Lịch sử trên máy sẽ không được chuyển. Hãy khởi động lại Olaz, đăng nhập và đồng bộ lại từ điện thoại.")
                            }
                    }
                    if engine.storageChangeNeedsRelaunch { Text("Hãy thoát và mở lại Olaz để dùng SQLite.") }
                    if let error = engine.storageSwitchError { Text(error).foregroundColor(.red).textSelection(.enabled) }
                }
            }
            .confirmationDialog("Xóa tài khoản đã lưu?", isPresented: Binding(get: { accountToRemove != nil }, set: { if !$0 { accountToRemove = nil } }), titleVisibility: .visible) {
                if let account = accountToRemove {
                    Button("Xóa \(account.displayName)", role: .destructive) { engine.removeAccount(account.id); accountToRemove = nil }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Phiên đăng nhập và dữ liệu cục bộ của \(accountToRemove?.displayName ?? "tài khoản này") sẽ bị xóa khỏi Olaz.")
            }
            .padding(24).tabItem { Label("Dữ liệu", systemImage: "externaldrive") }
        }.frame(width: 580, height: 440)
    }
}

struct MontereyAppearance: ViewModifier {
    @AppStorage(OlazPrefs.accent) private var accent = OlazAccent.blue
    @AppStorage(OlazPrefs.appIcon) private var icon = OlazAppIcon.c
    func body(content: Content) -> some View {
        content.tint(accent.color).accentColor(accent.color)
            .onAppear { applyIcon() }
            .onChange(of: icon) { _ in applyIcon() }
    }
    @MainActor private func applyIcon() {
        NSApp.applicationIconImage = icon == .c && Bundle.main.bundleURL.pathExtension == "app" ? nil : icon.image
    }
}
