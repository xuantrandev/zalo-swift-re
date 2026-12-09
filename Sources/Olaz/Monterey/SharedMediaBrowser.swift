import SwiftUI

struct MontereySharedMediaBrowser: View {
    @EnvironmentObject private var engine: ZaloEngine
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var ui: ConversationActionUI
    let conversationId: String
    @StateObject private var model: SharedMediaModel
    @State private var kind = SharedMediaKind.images
    @State private var search = ""

    init(conversationId: String, ui: ConversationActionUI) {
        self.conversationId = conversationId
        self.ui = ui
        _model = StateObject(wrappedValue: SharedMediaModel(conversationId: conversationId))
    }

    private var readable: Bool {
        engine.profile != nil && engine.conversationActions.hiddenKnown && !engine.isConversationLocked(conversationId)
    }
    private var items: [ChatMessage] {
        model.listing(kind, loaded: engine.messages[conversationId] ?? []).items.filter { message in
            var name = message.text
            switch message.kind {
            case .file(let title, _, _): name += title
            case .link(let title, let url, _, _, _): name += title + (url?.absoluteString ?? "")
            default: name += message.senderName
            }
            return MontereyNavigation.matches(name, query: search)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Kho lưu trữ").font(.headline)
                Spacer()
                Button("Làm mới") { Task { await model.refresh(using: engine) } }
                Button("Đóng") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("Nội dung", selection: $kind) {
                Text("Ảnh / Video").tag(SharedMediaKind.images)
                Text("Tệp").tag(SharedMediaKind.files)
                Text("Liên kết").tag(SharedMediaKind.links)
            }.pickerStyle(.segmented)
            TextField("Lọc nội dung đã tải", text: $search).textFieldStyle(.roundedBorder)
            if readable {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(items) { message in
                            MontereyMessageRow(message: message, reply: { _ in }).cardActionHost(message).id(message.id)
                        }
                        if model.feed(kind).phase == .loading { ProgressView() }
                        else if model.feed(kind).phase == .failed {
                            Text("Chưa tải được nội dung.").foregroundColor(.secondary)
                            Button("Thử lại") { Task { await model.retry(kind, using: engine) } }
                        } else if model.feed(kind).more {
                            Button("Tải thêm") { Task { await model.loadMore(kind, using: engine) } }
                        } else if items.isEmpty { Text("Không có nội dung phù hợp.").foregroundColor(.secondary) }
                    }.padding(10)
                }
            }
        }.padding(16).frame(minWidth: 660, minHeight: 520)
        .messageActionPresenter(conversationId: conversationId)
        .cardActionPresenter()
        .task(id: kind) { if readable { await model.loadIfNeeded(kind, using: engine) } }
        .onChange(of: readable) { if !$0 { dismiss() } }
    }
}
