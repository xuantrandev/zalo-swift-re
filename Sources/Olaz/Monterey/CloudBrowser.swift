import SwiftUI

@MainActor
protocol CloudSource: AnyObject {
    func cloudList(conversationId: String?, kind: CloudItemKind?, sortBySize: Bool, ascending: Bool, offset: Int, limit: Int) async -> CloudPage
}
extension ZaloEngine: CloudSource {}

/// Offset follows raw rows, so de-duplicating a page cannot move the next request backwards.
@MainActor
final class MontereyCloudModel: ObservableObject {
    @Published private(set) var items: [CloudItem] = []
    @Published private(set) var loading = false
    @Published private(set) var more = false
    @Published private(set) var error: String?
    private var offset = 0
    private var generation = UUID()

    func invalidate() {
        generation = UUID(); items = []; offset = 0; more = false; loading = false; error = nil
    }

    func load(source: CloudSource, conversationId: String?, kind: CloudItemKind?, bySize: Bool, ascending: Bool, reset: Bool) async {
        if reset { invalidate() }
        guard !loading, reset || more else { return }
        let token = generation
        loading = true; error = nil
        let page = await source.cloudList(conversationId: conversationId, kind: kind, sortBySize: bySize,
                                          ascending: ascending, offset: offset, limit: 60)
        guard generation == token, !Task.isCancelled else { return }
        loading = false
        if let failure = page.error { error = failure; return }
        offset += page.items.count
        var seen = Set(items.map(\.id))
        let fresh = page.items.filter { seen.insert($0.id).inserted }
        items += fresh
        more = page.hasMore && !fresh.isEmpty
    }
}

struct MontereyCloudBrowser: View {
    @EnvironmentObject private var engine: ZaloEngine
    @ObservedObject var ui: ConversationActionUI
    @StateObject private var model = MontereyCloudModel()
    @State private var kind = ""
    @State private var conversationId = ""
    @State private var sort = "newest"
    @State private var search = ""
    @State private var preview: CloudItem?
    private var readable: Bool { engine.profile != nil && engine.conversationActions.hiddenKnown && engine.cloud.hiddenLookup }
    private var queryId: String { "\(conversationId)|\(kind)|\(sort)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("zCloud").font(.title2)
                Spacer()
                Button("Làm mới") { engine.refreshCloud(); Task { await load(reset: true) } }
            }
            if let plan = engine.cloud.plan {
                Text("\(plan.name) · \(CloudFormat.size(plan.usage)) / \(CloudFormat.size(plan.quota))").foregroundColor(.secondary)
                if !plan.hasKey { Text("Cần đồng bộ khóa từ điện thoại để đọc nội dung mã hóa.").font(.caption) }
            }
            HStack {
                Picker("Loại", selection: $kind) {
                    Text("Tất cả").tag("")
                    ForEach(CloudItemKind.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Trò chuyện", selection: $conversationId) {
                    Text("Tất cả").tag("")
                    if let id = engine.selfConversationId ?? engine.cloud.selfId { Text("Cloud của tôi").tag(id) }
                    ForEach(engine.cloud.conversations.filter { $0.id != (engine.selfConversationId ?? engine.cloud.selfId) && !engine.isConversationLocked($0.id) }) { Text($0.name).tag($0.id) }
                }
                Picker("Sắp xếp", selection: $sort) {
                    Text("Mới nhất").tag("newest"); Text("Cũ nhất").tag("oldest")
                    Text("Lớn nhất").tag("largest"); Text("Nhỏ nhất").tag("smallest")
                }
            }
            TextField("Lọc tên trong nội dung đã tải", text: $search).textFieldStyle(.roundedBorder)
            if readable {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(model.items.filter { MontereyNavigation.matches($0.displayName + " " + $0.conversationName, query: search) && !engine.isConversationLocked($0.conversationId) }) { item in
                            Button { preview = item } label: {
                                HStack {
                                    CloudThumbnailView(item: item).frame(width: 56, height: 50).cornerRadius(5)
                                    VStack(alignment: .leading) {
                                        Text(item.displayName).lineLimit(1)
                                        Text("\(item.conversationLabel) · \(CloudFormat.size(item.size)) · \(CloudFormat.date(item.date))").font(.caption).foregroundColor(.secondary)
                                    }
                                    Spacer(); Image(systemName: "chevron.right")
                                }
                            }.buttonStyle(.plain)
                        }
                        if model.loading { ProgressView() }
                        else if let error = model.error {
                            Text(error).foregroundColor(.red)
                            Button("Thử lại") { Task { await load(reset: model.items.isEmpty) } }
                        } else if model.more {
                            Button("Tải thêm") { Task { await load(reset: false) } }
                        } else if model.items.isEmpty { Text("Chưa có nội dung trên zCloud.").foregroundColor(.secondary) }
                    }.padding(8)
                }
            } else { Text("Đang chờ trạng thái bảo mật của cuộc trò chuyện…") }
        }.padding(16)
        .task(id: queryId) { await load(reset: true) }
        .onAppear { engine.refreshCloud() }
        .onChange(of: engine.cloud.changed) { _ in Task { await load(reset: true) } }
        .onChange(of: readable) { value in
            model.invalidate(); preview = nil; CloudThumbnails.shared.reset()
            if value { Task { await load(reset: true) } }
        }
        .onChange(of: engine.conversationActions) { _ in
            if let item = preview, engine.isConversationLocked(item.conversationId) { preview = nil }
        }
        .sheet(item: $preview) { CloudPreviewSheet(item: $0, ui: ui) }
    }
    private func load(reset: Bool) async {
        guard readable else { return }
        await model.load(source: engine, conversationId: conversationId.isEmpty ? nil : conversationId,
                         kind: CloudItemKind(rawValue: kind), bySize: sort == "largest" || sort == "smallest",
                         ascending: sort == "oldest" || sort == "smallest", reset: reset)
    }
}
