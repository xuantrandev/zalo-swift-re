import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MontereyComposer: View {
    @EnvironmentObject private var engine: ZaloEngine
    @AppStorage(OlazPrefs.accent) private var accent = OlazAccent.blue
    let conversation: ZaloEngine.ConversationSummary
    @Binding var draft: ComposerDraft
    let sending: Bool
    let send: () -> Void
    @Binding var attachments: [PendingAttachment]
    @State private var previewAttachment: PendingAttachment?
    @State private var attaching = false
    @State private var attachmentNote: String?
    @State private var dropTarget = false
    @State private var height = ComposerTextView.lineHeight
    @State private var handle = ComposerHandle()
    @State private var query: MentionQuery?
    @State private var candidates: [MentionCandidate] = []
    @State private var highlighted = 0
    @State private var showStickers = false
    @State private var showPoll = false
    @State private var showCard = false
    @State private var showReminder = false
    @State private var reminderInfo: ReminderComposeInfo?
    @State private var preparingReminder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !attachments.isEmpty {
                ForEach(attachments) { attachment in
                    HStack {
                        Button { previewAttachment = attachment } label: {
                            Label(attachment.url.lastPathComponent, systemImage: attachment.asMedia ? "photo" : "doc").lineLimit(1)
                        }.buttonStyle(.plain)
                        Spacer()
                        Button("Bỏ") { attachments.removeAll { $0.id == attachment.id } }.disabled(attaching)
                    }
                }
                Button(attaching ? "Đang chuyển cho Zalo…" : "Gửi tệp đã chọn") { sendAttachments() }.disabled(attaching)
            }
            if let note = attachmentNote { Text(note).font(.caption).foregroundColor(.secondary) }
            if let reply = draft.replyTo {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Trả lời \(reply.senderName)").font(.caption).bold()
                        Text(reply.text).font(.caption).lineLimit(2)
                    }
                    Spacer()
                    Button("Hủy trả lời") { draft.replyTo = nil }
                }.padding(8).background(Color.accentColor.opacity(0.08)).cornerRadius(6)
            }
            if query != nil, !candidates.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                                Button { pick(candidate) } label: {
                                    Text(candidate.isAll ? "@All — Tất cả" : candidate.name)
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                                        .background(index == highlighted ? Color.accentColor.opacity(0.16) : .clear)
                                }.buttonStyle(.plain).id(index)
                            }
                        }
                    }.frame(maxHeight: 125)
                    .onChange(of: highlighted) { index in proxy.scrollTo(index) }
                }
            }
            HStack(alignment: .bottom, spacing: 10) {
                Menu {
                    Button("Ảnh hoặc Video…") { pickFiles(asMedia: true) }.disabled(attaching)
                    Button("Tệp…") { pickFiles(asMedia: false) }.disabled(attaching)
                    Menu("Chụp màn hình") {
                        Button("Kèm cửa sổ Olaz") { engine.startScreenCapture(in: conversation.id, withOlaz: true) }
                        Button("Ẩn cửa sổ Olaz") { engine.startScreenCapture(in: conversation.id, withOlaz: false) }
                    }
                    Button("Danh thiếp của tôi") { showCard = true }
                    Button("Nhắc hẹn") { prepareReminder() }.disabled(preparingReminder)
                    if conversation.isGroup { Button("Bình chọn") { showPoll = true } }
                    Button("Sticker") { showStickers = true }
                    Button("Emoji") { NSApp.orderFrontCharacterPalette(nil) }
                } label: { Image(systemName: "plus.circle").font(.title2) }.frame(width: 35)
                ComposerTextView(text: $draft.text, mentions: $draft.mentions, height: $height, focusTick: 0,
                                 handle: handle, mentionsEnabled: conversation.isGroup,
                                 onMentionQuery: { query = $0 }, onSuggestionKey: suggestionKey,
                                 onFiles: { urls in
                                     guard !attaching, engine.openConversationId == conversation.id else { return false }
                                     addFiles(urls, asMedia: true)
                                     return true
                                 }, onSend: send)
                    .frame(height: max(40, height)).padding(6)
                    .background(Color(nsColor: .textBackgroundColor)).cornerRadius(6)
                Button("Gửi") {
                    guard handle.textView?.hasMarkedText() != true else { return }
                    send()
                }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
                    .disabled(sending || draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(12)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTarget) { providers in
            receiveDrop(providers)
        }
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(dropTarget ? Color.accentColor : .clear, lineWidth: 2))
        .onAppear { ComposerTextView.accent = NSColor(accent.color) }
        .onChange(of: accent) { color in ComposerTextView.accent = NSColor(color.color) }
        .task(id: query) {
            guard let requested = query else { candidates = []; return }
            let found = await engine.mentionCandidates(in: conversation.id, query: requested.text, excluding: draft.mentions.map(\.uid))
            guard !Task.isCancelled, requested == query else { return }
            candidates = found; highlighted = 0
        }
        .popover(isPresented: $showStickers) { StickerPicker(conversationId: conversation.id) { showStickers = false } }
        .sheet(item: $previewAttachment) { LocalFilePreview(url: $0.url) }
        .sheet(isPresented: $showPoll) { PollCreateSheet(conversationId: conversation.id) }
        .sheet(isPresented: $showCard) { MyCardSheet(conversationId: conversation.id, conversationName: conversation.displayName) }
        .sheet(isPresented: $showReminder) {
            if let info = reminderInfo { ReminderComposeSheet(conversationId: conversation.id, info: info) }
        }
    }
    private func pickFiles(asMedia: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if asMedia { panel.allowedContentTypes = [.image, .movie] }
        panel.begin { response in
            guard response == .OK else { return }
            MainActor.onMainThread { addFiles(panel.urls, asMedia: asMedia) }
        }
    }
    private func addFiles(_ urls: [URL], asMedia: Bool) {
        guard engine.openConversationId == conversation.id, !attaching else { return }
        let existing = Set(attachments.map(\.url))
        attachments += AttachmentSelection.files(urls, asMedia: asMedia).filter { !existing.contains($0.url) }
    }
    private func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !attaching else { return false }
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                guard let url = url else { return }
                Task { @MainActor in addFiles([url], asMedia: true) }
            }
        }
        return true
    }
    private func sendAttachments() {
        guard !attaching, !attachments.isEmpty else { return }
        let selected = attachments
        let account = engine.profile?.userId
        attaching = true; attachmentNote = nil
        Task { @MainActor in
            // Keep different official paths separate; remove only the picks whose submission succeeded.
            for asMedia in [true, false] {
                let picks = selected.filter { $0.asMedia == asMedia }
                guard !picks.isEmpty else { continue }
                let outcome = asMedia ? await engine.sendMedia(picks.map(\.url), to: conversation.id)
                                      : await engine.sendFiles(picks.map(\.url), to: conversation.id)
                guard engine.profile?.userId == account else { return }
                switch outcome {
                case .done:
                    attachments.removeAll { picks.contains($0) }
                case .pending(let text):
                    attachments.removeAll { picks.contains($0) }
                    attachmentNote = text
                case .failed(let text): attachmentNote = text
                case .cancelled: break
                }
                engine.report(outcome, in: conversation.id)
            }
            attaching = false
        }
    }
    private func pick(_ candidate: MentionCandidate) {
        guard let query = query else { return }
        handle.insertMention(candidate, replacing: query.range)
        self.query = nil; candidates = []
    }
    private func suggestionKey(_ key: MentionKey) -> Bool {
        guard query != nil, !candidates.isEmpty else { return false }
        switch key {
        case .up: highlighted = max(0, highlighted - 1)
        case .down: highlighted = min(candidates.count - 1, highlighted + 1)
        case .confirm: pick(candidates[min(highlighted, candidates.count - 1)])
        case .cancel: query = nil; candidates = []
        }
        return true
    }
    private func prepareReminder() {
        preparingReminder = true
        Task { @MainActor in
            let info = await engine.reminderComposeInfo(for: conversation.id)
            preparingReminder = false
            guard engine.openConversationId == conversation.id else { return }
            if let info = info, info.allowed, !info.hidden { reminderInfo = info; showReminder = true }
            else { CardActionCenter.shared.show("Chưa thể tạo nhắc hẹn trong cuộc trò chuyện này.", in: conversation.id) }
        }
    }
}
