import SwiftUI

struct MontereySettingsView: View {
    @EnvironmentObject private var engine: ZaloEngine
    @State private var confirmSQLite = false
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
            }.padding(24).tabItem { Label("Dữ liệu", systemImage: "externaldrive") }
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
