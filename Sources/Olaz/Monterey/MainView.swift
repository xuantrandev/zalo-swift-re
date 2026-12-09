import SwiftUI
import AppKit

struct MontereyMainView: View {
    @EnvironmentObject private var engine: ZaloEngine
    var body: some View { MontereyWorkspace(engine: engine, ui: engine.conversationUI) }
}

private struct MontereyWorkspace: View {
    @ObservedObject var engine: ZaloEngine
    @ObservedObject var ui: ConversationActionUI
    @State private var destination: SidebarDestination? = .inbox
    @State private var pendingOpen: String?
    @State private var selected: String?
    @State private var attachments: [String: [PendingAttachment]] = [:]
    @State private var drafts: [String: ComposerDraft] = [:]
    @State private var query = ""
    @State private var hiddenPIN = ""
    @State private var hiddenError = false
    @State private var checkingPIN = false
    @State private var hiddenAttempt = UUID()
    @State private var inactiveSince: Date?
    @State private var showSwitcher = false
    @State private var showLabels = false
    @State private var showGroup = false
    @State private var showInspector = false
    @FocusState private var searchFocused: Bool

    private var current: SidebarDestination { destination ?? .inbox }
    private var rows: [ZaloEngine.ConversationSummary] {
        if current == .hidden {
            return ui.pinSearchIds.compactMap { id in engine.conversations.first { $0.id == id } }
        }
        return MontereyNavigation.rows(engine.visibleConversations, destination: current, query: query,
                                       extras: engine.conversationExtras, actions: engine.conversationActions)
    }
    private var conversation: ZaloEngine.ConversationSummary? {
        guard let id = selected else { return nil }
        if id == (engine.selfConversationId ?? engine.cloud.selfId) {
            return ZaloEngine.ConversationSummary(id: id, isGroup: false, name: "Cloud của tôi", pinned: false, members: 0, unread: 0)
        }
        return engine.conversations.first { $0.id == id } ?? MontereyNavigation.contactConversation(id, contacts: engine.contacts)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(engine.profile?.displayName ?? "Olaz").font(.headline)
                Spacer()
                if engine.call.busy || engine.call.incoming != nil {
                    Button("Mở cuộc gọi") { engine.showCallWindow() }.disabled(engine.call.nativePID == nil)
                }
                Button("Chuyển nhanh…") { showSwitcher = true }.keyboardShortcut("k", modifiers: .command)
                Button("Tạo nhóm") { showGroup = true }
                Button("Đồng bộ từ điện thoại") { engine.startTransfer() }.disabled(!engine.canStartTransfer)
                    .help(engine.transferStartBlockedReason.map { ZaloEngine.transferBlockedText($0) } ?? "Đồng bộ lịch sử tin nhắn")
            }.padding(12).background(.bar)
            if let transfer = engine.transfer { MontereyTransferView(state: transfer) }
            Divider()
            HSplitView {
                sidebar.frame(minWidth: 150, idealWidth: 175, maxWidth: 240)
                if current.isContacts {
                    MontereyContactsView(destination: current).frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
                } else if current == .zcloud {
                    MontereyCloudBrowser(ui: ui).frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    conversationList.frame(minWidth: 220, idealWidth: 270, maxWidth: 400)
                    detail.frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                    if showInspector, let conversation = conversation, !engine.isConversationLocked(conversation.id) {
                        MontereyInspector(conversation: conversation).id(conversation.id)
                            .frame(minWidth: 220, idealWidth: 260, maxWidth: 360)
                    }
                }
            }
        }
        .background(Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: [.command, .option]).hidden())
        .sheet(isPresented: $showSwitcher) { MontereyQuickSwitcher { open($0) } }
        .sheet(isPresented: $showLabels) { LabelManagerView() }
        .sheet(isPresented: $showGroup) { CreateGroupSheet(request: GroupComposeRequest()) }
        .conversationPrompts(engine: engine) { open($0) }
        .conversationToast(engine: engine)
        .callOverlay()
        .onChange(of: selected) { id in
            if let unlocked = ui.unlockedId, unlocked != id { ui.dropUnlock() }
            if let id = id, engine.conversationActions.hiddenKnown, !engine.isConversationLocked(id) { engine.openConversation(id); engine.markRead(id) }
            else { engine.closeConversation() }
        }
        .onChange(of: destination) { _ in
            query = ""; hiddenPIN = ""; hiddenError = false
            relock()
            if current.isContacts || current == .zcloud { selected = nil }
            if current == .myCloud { openMyCloud() }
            if let filter = current.officialFilter(defaultTab: engine.conversationExtras.defaultTab) {
                engine.setConversationFilter(filter.tab, labelIds: filter.labelIds)
            }
        }
        .onChange(of: engine.selfConversationId) { _ in if current == .myCloud { openMyCloud() } }
        .onChange(of: engine.cloud.selfId) { _ in if current == .myCloud { openMyCloud() } }
        .onChange(of: engine.navigationRequest) { id in
            if let id = id { engine.navigationRequest = nil; open(id) }
        }
        .onChange(of: engine.conversationActions) { _ in
            if engine.conversationActions.hiddenKnown, let id = pendingOpen { pendingOpen = nil; open(id) }
            if let id = selected, engine.isConversationLocked(id) { selected = nil }
        }
        .onChange(of: ui.unlockedId) { _ in
            if let id = selected, engine.isConversationLocked(id) { selected = nil }
        }
        .onChange(of: ui.removal) { removal in
            if let id = selected, removal?.ids.contains(id) == true { selected = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in inactiveSince = Date() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if let since = inactiveSince, HiddenStateGuard.shouldRelock(inactiveFor: Date().timeIntervalSince(since)) { relock() }
            inactiveSince = nil
        }
        .onAppear {
            engine.setConversationFilter(engine.conversationExtras.defaultTab)
            if let id = engine.navigationRequest { engine.navigationRequest = nil; open(id) }
        }
        .onDisappear { engine.closeConversation(); ui.relock() }
    }

    private var sidebar: some View {
        List(selection: $destination) {
            Section("Trò chuyện") {
                Label("Tin nhắn", systemImage: "bubble.left.and.bubble.right").tag(SidebarDestination.inbox)
                Label("Chưa đọc", systemImage: "envelope.badge").tag(SidebarDestination.unread)
                if engine.conversationExtras.archivedEnabled { Label("Khác", systemImage: "tray").tag(SidebarDestination.other) }
                Label("Tin nhắn từ người lạ", systemImage: "person.crop.circle.badge.questionmark").tag(SidebarDestination.strangers)
                if engine.conversationActions.hiddenEnabled { Label("Trò chuyện ẩn", systemImage: "lock").tag(SidebarDestination.hidden) }
            }
            Section("Lưu trữ") {
                Label("Cloud của tôi", systemImage: "cloud").tag(SidebarDestination.myCloud)
                Label("zCloud", systemImage: "externaldrive.badge.icloud").tag(SidebarDestination.zcloud)
            }
            Section("Danh bạ") {
                Label("Bạn bè", systemImage: "person.2").tag(SidebarDestination.friends)
                Label("Nhóm", systemImage: "person.3").tag(SidebarDestination.groups)
                Label("Lời mời (\(engine.contacts.pendingRequestCount))", systemImage: "person.badge.plus").tag(SidebarDestination.requests)
                Label("Thêm bạn", systemImage: "magnifyingglass").tag(SidebarDestination.addFriend)
            }
            Section("Phân loại") {
                ForEach(engine.conversationExtras.labels) { label in
                    Label { Text(label.name) } icon: { Circle().fill(label.color).frame(width: 9, height: 9) }
                        .tag(SidebarDestination.label(label.id))
                }
                Button("Quản lý phân loại…") { showLabels = true }
            }
        }.listStyle(.sidebar)
    }

    private var conversationList: some View {
        VStack(spacing: 0) {
            if current == .hidden {
                HStack {
                    SecureField("Mã PIN 4 chữ số", text: $hiddenPIN).onSubmit(checkPIN)
                    Button("Mở", action: checkPIN).disabled(checkingPIN || hiddenPIN.count != 4)
                }.padding(10)
                if hiddenError { Text(HiddenChatFlow.wrongPIN).font(.caption).foregroundColor(.red) }
                if !ui.pinSearchIds.isEmpty { Button("Khóa lại", action: relock).padding(6) }
            } else {
                TextField("Tìm cuộc trò chuyện", text: $query).textFieldStyle(.roundedBorder).focused($searchFocused).padding(10)
            }
            List(selection: $selected) {
                ForEach(rows) { conversation in
                    MontereyConversationRow(conversation: conversation, hidden: current == .hidden)
                        .tag(conversation.id)
                        .contextMenu { ConversationActionsMenu(conversationId: conversation.id, showLabelManager: $showLabels) }
                }
            }.listStyle(.sidebar)
            .onChange(of: selected) { id in
                if current == .hidden, let id = id, !ui.isUnlocked(id) {
                    if engine.unlockFromPINSearch(id) { engine.openConversation(id); engine.markRead(id) }
                    else { selected = nil }
                }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let conversation = conversation, engine.conversationActions.hiddenKnown, !engine.isConversationLocked(conversation.id) {
            VStack(spacing: 0) {
                HStack {
                    ConversationHeaderMenu(conversationId: conversation.id)
                    Spacer()
                    Button("Thông tin") {
                        if showInspector { showInspector = false }
                        else { InspectorRoom.make(in: NSApp.keyWindow) { showInspector = true } }
                    }.keyboardShortcut("i", modifiers: [.command, .option])
                }.padding(8)
                MontereyChatView(conversation: conversation, draft: Binding(
                    get: { drafts[conversation.id] ?? ComposerDraft(text: "") }, set: { drafts[conversation.id] = $0 }
                ), attachments: Binding(get: { attachments[conversation.id] ?? [] }, set: { attachments[conversation.id] = $0 })).id(conversation.id)
            }
        } else {
            Text("Chọn một cuộc trò chuyện").foregroundColor(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func open(_ id: String) {
        guard engine.conversationActions.hiddenKnown else { pendingOpen = id; return }
        if current.isContacts || current == .zcloud || (current == .hidden && !engine.conversationActions.isHidden(id)) { destination = .inbox }
        if engine.isConversationLocked(id) { engine.conversationPrompt = .unlock(id: id); return }
        selected = id
        engine.openConversation(id); engine.markRead(id)
    }
    private func openMyCloud() {
        guard let id = engine.selfConversationId ?? engine.cloud.selfId else { engine.refreshCloud(); return }
        open(id)
    }
    private func relock() {
        hiddenAttempt = UUID()
        if let id = selected, engine.conversationActions.isHidden(id) { selected = nil }
        ui.relock()
    }
    private func checkPIN() {
        guard !checkingPIN, hiddenPIN.count == 4 else { return }
        checkingPIN = true; hiddenError = false
        let pin = hiddenPIN
        let attempt = hiddenAttempt
        Task { @MainActor in
            let ids = await engine.hiddenConversations(matching: pin)
            checkingPIN = false; hiddenPIN = ""
            guard current == .hidden, attempt == hiddenAttempt else { return }
            hiddenError = ids == nil
        }
    }
}

struct MontereyConversationRow: View {
    @EnvironmentObject private var engine: ZaloEngine
    let conversation: ZaloEngine.ConversationSummary
    var hidden = false
    var body: some View {
        HStack(spacing: 8) {
            RemoteAvatar(url: conversation.avatar, name: conversation.displayName, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(conversation.displayName).font(.headline).lineLimit(1)
                    if conversation.pinned { Image(systemName: "pin.fill").font(.caption) }
                    MutedBell(conversationId: conversation.id)
                    Spacer()
                    if !hidden, conversation.unread > 0 { Text("\(conversation.unread)").font(.caption).foregroundColor(.accentColor) }
                }
                if !hidden { Text(conversation.preview?.text ?? "").font(.caption).foregroundColor(.secondary).lineLimit(1) }
            }
        }.padding(.vertical, 5)
    }
}

struct MontereyTransferView: View {
    @EnvironmentObject private var engine: ZaloEngine
    let state: MessageTransferState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(state.officialTitle ?? "Đồng bộ tin nhắn").font(.headline)
            Text(detail).font(.callout)
            if let message = state.message { Text(message).font(.caption).foregroundColor(.secondary) }
            if let progress = state.progress { ProgressView(value: progress) }
            HStack {
                switch state.phase {
                case .offer:
                    Button("Đồng bộ ngay") { engine.respondToTransfer(accept: true) }.buttonStyle(.borderedProminent)
                    Button("Để sau") { engine.respondToTransfer(accept: false) }
                case .waitingForPhone, .transferring:
                    ProgressView().controlSize(.small)
                    Button("Hủy đồng bộ") { engine.respondToTransfer(accept: false) }
                case .finished:
                    Button("Đóng") { engine.dismissTransfer() }
                case .failed:
                    if state.canRetry { Button("Thử lại") { engine.respondToTransfer(accept: true) } }
                    Button("Đóng") { engine.dismissTransfer() }
                }
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial)
    }

    private var detail: String {
        switch state.phase {
        case .offer: return state.officialDescription ?? "Đồng bộ lịch sử từ điện thoại để đọc tin nhắn trên máy này."
        case .waitingForPhone: return "Hãy mở Zalo và xác nhận đồng bộ trên điện thoại."
        case .transferring: return "Đang đồng bộ \(state.syncedConversations) cuộc trò chuyện…"
        case .finished: return "Đã đồng bộ tin nhắn."
        case .failed(let text): return text
        }
    }
}
