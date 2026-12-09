import SwiftUI

struct MontereyInspector: View {
    @EnvironmentObject private var engine: ZaloEngine
    let conversation: ZaloEngine.ConversationSummary
    @State private var members: [MentionCandidate] = []
    @State private var membersLoaded = false
    @State private var showMedia = false
    @State private var showGroup = false
    @State private var showLabels = false
    @State private var profile: ProfileRequest?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RemoteAvatar(url: conversation.avatar, name: conversation.displayName, size: 72).frame(maxWidth: .infinity)
                Text(conversation.displayName).font(.title3).frame(maxWidth: .infinity)
                if conversation.isGroup { Text("\(conversation.members) thành viên").foregroundColor(.secondary) }
                Button("Kho lưu trữ — Ảnh, Video, Tệp, Liên kết") { showMedia = true }
                ConversationActionsMenu(conversationId: conversation.id, showLabelManager: $showLabels)
                if !conversation.isGroup {
                    Button("Xem hồ sơ") { profile = ProfileRequest(uid: conversation.id, conversationId: conversation.id, name: conversation.displayName, avatar: conversation.avatar) }
                    Button("Tạo nhóm với người này") { showGroup = true }
                }
                if conversation.isGroup {
                    Divider()
                    Text("Thành viên").font(.headline)
                    if !membersLoaded { ProgressView() }
                    ForEach(members.filter { !$0.isAll }) { member in
                        Button {
                            profile = ProfileRequest(uid: member.id, conversationId: conversation.id, name: member.name, avatar: member.avatar)
                        } label: {
                            HStack { RemoteAvatar(url: member.avatar, name: member.name, size: 28); Text(member.name).lineLimit(1) }
                        }.buttonStyle(.plain)
                    }
                    if membersLoaded, members.isEmpty { Text("Chưa đọc được danh sách thành viên.").font(.caption).foregroundColor(.secondary) }
                }
            }.padding(16)
        }
        .task(id: conversation.id) {
            if conversation.isGroup { members = await engine.mentionCandidates(in: conversation.id, query: "", excluding: []); membersLoaded = true }
        }
        .sheet(isPresented: $showMedia) { MontereySharedMediaBrowser(conversationId: conversation.id, ui: engine.conversationUI) }
        .sheet(item: $profile) { ContactProfileSheet(request: $0) }
        .sheet(isPresented: $showLabels) { LabelManagerView() }
        .sheet(isPresented: $showGroup) { CreateGroupSheet(request: GroupComposeRequest(members: [conversation.id])) }
    }
}
