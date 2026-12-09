import SwiftUI

struct MontereyContactsView: View {
    @EnvironmentObject private var engine: ZaloEngine
    let destination: SidebarDestination
    @State private var query = ""
    @State private var phone = ""
    @State private var greeting = ""
    @State private var busy: Set<String> = []
    @State private var showingGroup = false
    @State private var profile: ProfileRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.title2)
                Spacer()
                if destination == .groups { Button("Tạo nhóm") { showingGroup = true } }
                Button("Làm mới") { engine.refreshContacts() }
            }
            if let notice = engine.contacts.notice {
                Text(notice.text).foregroundColor(notice.ok ? .secondary : .red).font(.callout)
            }
            if destination == .addFriend {
                addFriend
            } else {
                TextField("Tìm theo tên", text: $query).textFieldStyle(.roundedBorder)
                if destination == .requests { requests }
                else { directory }
            }
        }.padding(16)
        .onAppear { engine.refreshContacts() }
        .onChange(of: engine.contacts.notice?.seq) { _ in busy = [] }
        .onChange(of: engine.contacts.search.user?.id) { _ in greeting = engine.contacts.search.user?.defaultMessage ?? "" }
        .onDisappear { if destination == .addFriend { engine.resetFriendSearch() } }
        .sheet(isPresented: $showingGroup) { CreateGroupSheet(request: GroupComposeRequest()) }
        .sheet(item: $profile) { ContactProfileSheet(request: $0) }
    }

    private var title: String {
        switch destination {
        case .groups: return "Nhóm"
        case .requests: return "Lời mời kết bạn"
        case .addFriend: return "Thêm bạn"
        default: return "Bạn bè"
        }
    }
    private var directory: some View {
        List {
            if destination == .groups {
                if !engine.contacts.groupsLoaded { ProgressView("Đang tải nhóm…") }
                ForEach(engine.visibleGroups.filter { MontereyNavigation.matches($0.name, query: query) }) { group in
                    HStack {
                        RemoteAvatar(url: group.avatar, name: group.name, size: 36)
                        VStack(alignment: .leading) { Text(group.name); Text("\(group.members) thành viên").font(.caption).foregroundColor(.secondary) }
                        Spacer()
                        Button("Mở nhóm") { engine.openContactConversation(group.id) }
                    }.padding(.vertical, 4)
                }
            } else {
                if !engine.contacts.friendsLoaded { ProgressView("Đang tải bạn bè…") }
                ForEach(engine.visibleFriends.filter { MontereyNavigation.matches($0.name, query: query) }) { friend in
                    HStack {
                        RemoteAvatar(url: friend.avatar, name: friend.name, size: 36)
                        VStack(alignment: .leading) {
                            Text(friend.name)
                            if friend.online { Text("Đang hoạt động").font(.caption).foregroundColor(.secondary) }
                        }
                        Spacer()
                        Button("Hồ sơ") { profile = ProfileRequest(uid: friend.id, conversationId: friend.id, name: friend.name, avatar: friend.avatar) }
                        Button("Nhắn tin") { engine.openContactConversation(friend.id) }
                    }.padding(.vertical, 4)
                }
            }
            if !engine.conversationActions.hiddenKnown { Text("Đang đọc trạng thái trò chuyện ẩn…").foregroundColor(.secondary) }
        }
    }
    private var requests: some View {
        List {
            Section("Đã nhận") {
                if engine.contacts.loadingRequests { ProgressView() }
                ForEach(engine.contacts.received.filter { MontereyNavigation.matches($0.name, query: query) }) { request in
                    requestRow(request, incoming: true)
                }
                if engine.contacts.received.isEmpty { Text("Chưa có lời mời").foregroundColor(.secondary) }
            }
            Section("Đã gửi") {
                ForEach(engine.contacts.sent.filter { MontereyNavigation.matches($0.name, query: query) }) { request in
                    requestRow(request, incoming: false)
                }
                if engine.contacts.sent.isEmpty { Text("Chưa có lời mời").foregroundColor(.secondary) }
            }
        }
    }
    private func requestRow(_ request: ContactsState.FriendRequest, incoming: Bool) -> some View {
        HStack {
            RemoteAvatar(url: request.avatar, name: request.name, size: 36)
            VStack(alignment: .leading) { Text(request.name); Text(request.message).font(.caption).foregroundColor(.secondary) }
            Spacer()
            if incoming {
                Button("Từ chối") { busy.insert(request.id); engine.declineFriendRequest(request.id) }
                Button("Chấp nhận") { busy.insert(request.id); engine.acceptFriendRequest(request.id) }
            } else { Button("Thu hồi lời mời") { busy.insert(request.id); engine.cancelFriendRequest(request.id) } }
        }.padding(.vertical, 4).disabled(busy.contains(request.id))
    }
    private var addFriend: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Số điện thoại", text: $phone).textFieldStyle(.roundedBorder).onSubmit { engine.findFriend(byPhone: phone) }
                Button("Tìm") { engine.findFriend(byPhone: phone) }.disabled(engine.contacts.search.status == .searching)
            }
            if engine.contacts.search.status == .searching { ProgressView("Đang tìm…") }
            if let error = engine.contacts.search.error { Text(error).foregroundColor(.red) }
            if let user = engine.contacts.search.user {
                HStack { RemoteAvatar(url: user.avatar, name: user.name, size: 48); Text(user.name).font(.headline) }
                Text(user.bio).foregroundColor(.secondary)
                if user.isSelf { Text("Đây là tài khoản của bạn.") }
                else if user.isFriend { Button("Nhắn tin") { engine.openContactConversation(user.id) } }
                else if user.requested { Text("Đã gửi lời mời kết bạn.") }
                else if user.requesting { Text("Người này đã gửi lời mời. Hãy chấp nhận trong mục Lời mời kết bạn.") }
                else {
                    TextField("Lời nhắn", text: $greeting).textFieldStyle(.roundedBorder)
                        .onChange(of: greeting) { text in if text.count > user.maxMessage { greeting = String(text.prefix(user.maxMessage)) } }
                    Button("Gửi lời mời kết bạn") { busy.insert(user.id); engine.sendFriendRequest(to: user.id, message: greeting) }
                        .disabled(busy.contains(user.id) || greeting.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            Spacer()
        }
    }
}

struct MontereyQuickSwitcher: View {
    @EnvironmentObject private var engine: ZaloEngine
    @Environment(\.dismiss) private var dismiss
    var open: (String) -> Void
    @State private var query = ""
    @State private var selected: String?
    @FocusState private var focused: Bool
    private var rows: [ZaloEngine.ConversationSummary] {
        var known = Set<String>()
        let conversations = engine.visibleConversations.filter { $0.id != ConversationExtras.strangerBoxId }
        let contacts = engine.visibleFriends.compactMap { MontereyNavigation.contactConversation($0.id, contacts: engine.contacts) }
            + engine.visibleGroups.compactMap { MontereyNavigation.contactConversation($0.id, contacts: engine.contacts) }
        return (conversations + contacts).filter { known.insert($0.id).inserted && MontereyNavigation.matches($0.displayName, query: query) }
    }
    var body: some View {
        VStack(spacing: 12) {
            Text("Chuyển cuộc trò chuyện").font(.headline)
            TextField("Tên người hoặc nhóm", text: $query).textFieldStyle(.roundedBorder).focused($focused).onSubmit(choose)
            List(selection: $selected) {
                ForEach(rows) { conversation in
                    Text(conversation.displayName).tag(conversation.id)
                        .onTapGesture(count: 2) { selected = conversation.id; choose() }
                }
            }
            HStack { Button("Hủy") { dismiss() }.keyboardShortcut(.cancelAction); Spacer(); Button("Mở", action: choose).keyboardShortcut(.defaultAction).disabled(rows.isEmpty) }
        }.padding(16).frame(width: 460, height: 420)
        .onAppear { focused = true; selected = rows.first?.id }
        .onChange(of: query) { _ in selected = rows.first?.id }
        .onMoveCommand { direction in
            guard !rows.isEmpty else { return }
            let index = rows.firstIndex { $0.id == selected } ?? 0
            if direction == .down { selected = rows[min(index + 1, rows.count - 1)].id }
            if direction == .up { selected = rows[max(index - 1, 0)].id }
        }
    }
    private func choose() {
        guard let id = selected ?? rows.first?.id, rows.contains(where: { $0.id == id }) else { return }
        open(id); dismiss()
    }
}
