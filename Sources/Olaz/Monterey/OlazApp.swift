import AppKit
import SwiftUI

struct OlazApp: App {
    @StateObject private var engine = ZaloEngine()

    var body: some Scene {
        WindowGroup {
            MontereyRootView()
                .environmentObject(engine)
                .environmentObject(engine.accountStore)
                .modifier(MontereyAppearance())
                .frame(minWidth: 980, minHeight: 560)
                .task { engine.start() }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandMenu("Tài khoản") {
                ForEach(engine.accountStore.accounts) { account in
                    Button(account.id == engine.accountStore.activeID ? "✓ \(account.displayName)" : account.displayName) {
                        engine.switchAccount(to: account.id)
                    }
                    .disabled(account.id == engine.accountStore.activeID)
                }
                Button("Thêm tài khoản…") { engine.addAccount() }
                Divider()
                Button("Lấy mã QR mới") { engine.refreshQR() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Đồng bộ tin nhắn từ điện thoại") { engine.startTransfer() }
                    .disabled(!engine.canStartTransfer)
                Button("Đăng xuất") { engine.logOut() }
                    .disabled(engine.profile == nil)
            }
            CommandMenu("Nhà phát triển") {
                Toggle("Hiện renderer Zalo chính thức", isOn: $engine.isDebugRendererVisible)
            }
        }
        Settings {
            MontereySettingsView().environmentObject(engine).environmentObject(engine.accountStore).modifier(MontereyAppearance())
        }
    }
}

struct MontereyRootView: View {
    @EnvironmentObject private var engine: ZaloEngine

    var body: some View {
        Group {
            if engine.storageChangeNeedsRelaunch {
                VStack(spacing: 16) {
                    Text("Đã chọn SQLite").font(.title)
                    Text("Hãy thoát và mở lại Olaz, đăng nhập rồi đồng bộ lịch sử tin nhắn từ điện thoại.")
                        .multilineTextAlignment(.center)
                    Button("Thoát Olaz") { NSApp.terminate(nil) }
                }.padding(40).frame(maxWidth: 500)
            } else { switch engine.phase {
            case .starting:
                status("Đang khởi động Olaz…")
            case .preparing(let setup):
                VStack(spacing: 16) {
                    Text("Chuẩn bị Olaz").font(.title)
                    Text("Tải phần lõi Zalo PC chính thức và kiểm tra chữ ký VNG (khoảng 340 MB).")
                    if let failure = setup.failure {
                        Text(failure).foregroundColor(.red).textSelection(.enabled)
                        Button("Thử lại") { engine.retryRuntimeSetup() }
                    } else {
                        ProgressView()
                        Text(runtimeStatus(setup.step)).foregroundColor(.secondary)
                    }
                }.padding(40).frame(maxWidth: 500)
            case .login(let state):
                MontereyLoginView(state: state)
            case .signingIn:
                status("Đang đăng nhập và tải dữ liệu…")
            case .ready:
                MontereyMainView()
            }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func status(_ text: String) -> some View {
        VStack(spacing: 16) { ProgressView(); Text(text) }
    }

    private func runtimeStatus(_ step: ZaloRuntimeInstaller.Step) -> String {
        switch step {
        case .looking: return "Đang chuẩn bị…"
        case .downloading(let received, let total):
            let size = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
            return total.map { "Đang tải: \(size) / \(ByteCountFormatter.string(fromByteCount: $0, countStyle: .file))" } ?? "Đang tải: \(size)"
        case .verifying: return "Đang kiểm tra chữ ký VNG…"
        case .installing: return "Đang cài đặt…"
        }
    }
}

private struct MontereyLoginView: View {
    @EnvironmentObject private var engine: ZaloEngine
    let state: ZaloEngine.LoginState

    var body: some View {
        VStack(spacing: 18) {
            Text("Đăng nhập bằng Zalo").font(.title)
            if let notice = engine.signOutNotice { Text(notice).foregroundColor(.orange) }
            Text(instruction).multilineTextAlignment(.center)
            Group {
                if case .waitingConfirm(let name, _) = state.step {
                    VStack(spacing: 16) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 50)).foregroundColor(.green)
                        Text(name).font(.headline)
                        Text("Chọn Đăng nhập trên điện thoại để tiếp tục.")
                    }
                } else if let data = state.qrPNG {
                    QRCodeView(data: data).id(data)
                        .padding(16).background(Color.white).opacity(state.step == .expired ? 0.35 : 1)
                        .accessibilityLabel("Mã QR đăng nhập Zalo")
                } else {
                    ProgressView()
                }
            }.frame(width: 240, height: 240)
            Button("Lấy mã QR mới") { engine.refreshQR() }.buttonStyle(.borderedProminent)
        }.padding(32).frame(maxWidth: 520)
    }

    private var instruction: String {
        switch state.step {
        case .generating: return "Đang tạo mã QR…"
        case .waitingScan: return state.isSecondQR ? "Đã quét lần 1. Hãy quét mã mới để xác nhận thiết bị." : "Mở Zalo trên điện thoại, nhấn biểu tượng QR rồi quét mã dưới đây."
        case .waitingConfirm: return "Đang chờ xác nhận trên điện thoại…"
        case .expired: return "Mã QR đã hết hạn. Hãy lấy mã mới."
        case .failed(let text): return text
        }
    }
}
