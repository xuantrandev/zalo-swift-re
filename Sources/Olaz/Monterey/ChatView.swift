import SwiftUI

private struct MessageFrames: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Geometry is keyed by message identity, so prepending a page can restore the same visible row.
struct ChatScrollSnapshot: Equatable {
    var id: String
    var offset: CGFloat
    var height: CGFloat

    static func visible(in frames: [String: CGRect], viewport: CGFloat) -> ChatScrollSnapshot? {
        frames.filter { $0.key != "chat-bottom" && $0.value.maxY > 0 && $0.value.minY < viewport }
            .min { $0.value.minY < $1.value.minY }
            .map { ChatScrollSnapshot(id: $0.key, offset: $0.value.minY, height: $0.value.height) }
    }

    func anchor(viewport: CGFloat) -> UnitPoint {
        let travel = viewport - height
        return UnitPoint(x: 0, y: travel > 0 ? offset / travel : 0)
    }
}

struct MontereyChatView: View {
    @EnvironmentObject private var engine: ZaloEngine
    @AppStorage(OlazPrefs.wallpaper) private var wallpaper = ChatWallpaper.none
    let conversation: ZaloEngine.ConversationSummary
    @Binding var draft: ComposerDraft
    @Binding var attachments: [PendingAttachment]
    @State private var sending = false
    @State private var sendFailed = false
    @State private var sendTick = 0
    @State private var frames: [String: CGRect] = [:]
    @State private var nearBottom = true
    @State private var initialScrollDone = false
    @State private var restore: ChatScrollSnapshot?
    @State private var loadingHistory = false
    @State private var historyFirstId: String?
    @State private var followUpdate = true
    @State private var search = ""
    @State private var searchOpen = false
    @State private var jumpTo: String?
    @State private var starredOnly = false
    @State private var historyTimeout: Task<Void, Never>?

    private var messages: [ChatMessage] { engine.messages[conversation.id] ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(conversation.displayName).font(.headline)
                ChatCallButtons(conversation: conversation)
                Spacer()
                Button("Tìm tin nhắn") { searchOpen.toggle() }.keyboardShortcut("f", modifiers: .command)
                Toggle("Đánh dấu", isOn: $starredOnly).toggleStyle(.button)
                if let name = engine.typing[conversation.id] {
                    Text("\(name) đang nhập…").font(.caption).foregroundColor(.secondary)
                }
            }.padding(14)
            if searchOpen {
                TextField("Tìm trong lịch sử đã tải", text: $search).textFieldStyle(.roundedBorder).padding(.horizontal, 12)
            }
            PinnedBar(conversationId: conversation.id) { item in
                if let message = item.message(in: messages) { jumpTo = message.id }
                else if item.kind == .poll { CardActionCenter.shared.poll = PollRequest(conversationId: conversation.id, pollId: item.ref.split(separator: ":").last.map(String.init) ?? item.ref) }
                else { CardActionCenter.shared.show("Nội dung ghim chưa có trong lịch sử đã tải.", in: conversation.id) }
            }
            Divider()
            GeometryReader { viewport in
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if engine.hasMoreHistory[conversation.id] == true {
                                Button(loadingHistory ? "Đang tải…" : "Tải tin nhắn cũ hơn") {
                                    restore = ChatScrollSnapshot.visible(in: frames, viewport: viewport.size.height)
                                    historyFirstId = messages.first?.id
                                    loadingHistory = true
                                    engine.loadOlderMessages(conversation.id)
                                    historyTimeout?.cancel()
                                    historyTimeout = Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 20_000_000_000)
                                        guard !Task.isCancelled else { return }
                                        loadingHistory = false
                                        restore = nil
                                    }
                                }.disabled(loadingHistory).frame(maxWidth: .infinity)
                            }
                            ForEach(messages.filter { (!starredOnly || $0.menu.starred) && (!searchOpen || MontereyNavigation.matches($0.text, query: search)) }) { message in
                                MontereyMessageRow(message: message) { draft.replyTo = $0 }
                                    .cardActionHost(message)
                                    .id(message.id)
                                    .background(GeometryReader { geo in
                                        Color.clear.preference(key: MessageFrames.self,
                                            value: [message.id: geo.frame(in: .named("chat-viewport"))])
                                    })
                            }
                            Color.clear.frame(height: 1).id("chat-bottom")
                                .background(GeometryReader { geo in
                                    Color.clear.preference(key: MessageFrames.self,
                                        value: ["chat-bottom": geo.frame(in: .named("chat-viewport"))])
                                })
                        }.padding(14)
                    }
                    .coordinateSpace(name: "chat-viewport")
                    .onPreferenceChange(MessageFrames.self) { next in
                        frames = next
                        if let bottom = next["chat-bottom"] {
                            nearBottom = bottom.maxY <= viewport.size.height + 90
                        } else { nearBottom = false }
                        if !initialScrollDone, !messages.isEmpty {
                            proxy.scrollTo("chat-bottom", anchor: .bottom)
                            initialScrollDone = true
                        }
                    }
                    .onReceive(engine.$messages) { next in
                        if next[conversation.id] != messages { followUpdate = nearBottom }
                    }
                    .onChange(of: messages) { next in
                        if loadingHistory {
                            if next.first?.id != historyFirstId, let saved = restore {
                                restorePosition(saved, proxy: proxy, viewport: viewport.size.height)
                            }
                        } else if followUpdate || !initialScrollDone {
                            proxy.scrollTo("chat-bottom", anchor: .bottom)
                            initialScrollDone = true
                        }
                        if NSApp.isActive { engine.markRead(conversation.id) }
                    }
                    .onChange(of: jumpTo) { id in
                        if let id = id { search = ""; starredOnly = false; DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }; jumpTo = nil }
                    }
                    .onChange(of: sendTick) { _ in proxy.scrollTo("chat-bottom", anchor: .bottom) }
                    .onChange(of: engine.hasMoreHistory[conversation.id]) { more in
                        if more == false, loadingHistory {
                            if let saved = restore { restorePosition(saved, proxy: proxy, viewport: viewport.size.height) }
                            else { loadingHistory = false; historyTimeout?.cancel() }
                        }
                    }
                    .onChange(of: engine.historyTicks[conversation.id]) { _ in
                        if let saved = restore { restorePosition(saved, proxy: proxy, viewport: viewport.size.height) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if !nearBottom {
                            Button { proxy.scrollTo("chat-bottom", anchor: .bottom) } label: {
                                Image(systemName: "arrow.down.circle.fill").font(.title)
                            }.buttonStyle(.plain).padding().help("Tin nhắn mới nhất")
                        }
                    }
                }
            }
            .background {
                if let image = wallpaper.image { Image(nsImage: image).resizable().scaledToFill().clipped() }
            }
            Divider()
            if sendFailed {
                Text("Chưa gửi được tin nhắn. Nội dung đã được giữ lại để thử lại.")
                    .font(.caption).foregroundColor(.red).padding(.top, 6)
            }
            MontereyComposer(conversation: conversation, draft: $draft, sending: sending, send: send, attachments: $attachments)

        }
        .messageActionPresenter(conversationId: conversation.id)
        .cardActionPresenter()
        .composerPrompts()
        .onAppear { recoverDraft() }
        .onChange(of: engine.failedDrafts.revision) { _ in recoverDraft() }
        .onDisappear { historyTimeout?.cancel(); CardActionCenter.shared.reset() }
    }

    private func restorePosition(_ saved: ChatScrollSnapshot, proxy: ScrollViewProxy, viewport: CGFloat) {
        // Wait for SwiftUI to lay out the inserted rows before applying the saved row geometry.
        DispatchQueue.main.async {
            proxy.scrollTo(saved.id, anchor: saved.anchor(viewport: viewport))
            restore = nil
            loadingHistory = false
            historyTimeout?.cancel()
        }
    }

    private func recoverDraft() {
        guard let failed = engine.failedDrafts.takeWithNotice(for: conversation.id) else { return }
        draft = draft.appending(failed.draft)
        sendFailed = failed.notice
    }

    private func send() {
        let saved = draft
        let text = saved.text
        guard !sending, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        sending = true
        sendFailed = false
        draft = ComposerDraft(text: "")
        let id = conversation.id
        let account = engine.profile?.userId
        Task { @MainActor in
            let sent = await engine.sendText(text, to: id, quoting: saved.replyTo?.id, mentions: saved.mentions)
            guard engine.profile?.userId == account else { return }
            if !sent { engine.failedDrafts.stash(saved, for: id) }
            sending = false
            if sent { nearBottom = true; sendTick += 1 }
        }
    }
}

