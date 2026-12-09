import SwiftUI

struct MontereyMessageRow: View {
    @Environment(\.cardActions) private var cardActions
    @EnvironmentObject private var engine: ZaloEngine
    @ObservedObject private var center = CardActionCenter.shared
    @AppStorage(OlazPrefs.textSize) private var textSize = OlazTextSize.standard
    let message: ChatMessage
    var reply: (ChatMessage) -> Void
    @State private var showReactions = false

    var body: some View {
        HStack {
            if message.isMine { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 6) {
                if !message.isMine { Text(message.senderName).font(.caption).foregroundColor(.secondary) }
                if let quote = message.quote {
                    VStack(alignment: .leading) { Text(quote.senderName).font(.caption).bold(); Text(quote.text).font(.caption).lineLimit(3) }
                        .padding(6).background(Color.primary.opacity(0.06)).cornerRadius(5)
                }
                content.font(.system(size: 14 * textSize.scale))
                if let caption = message.caption { selectableText(caption) }
                if !message.cardButtons.isEmpty { CardButtonBar(buttons: message.cardButtons.filter { $0.ref != "call:back" }) }
                if message.suggestsStickers { StickerSuggestionStrip() }
                if !message.reactions.isEmpty {
                    Button { showReactions = true } label: {
                        HStack(spacing: 5) {
                            ForEach(message.reactions) { reaction in
                                Text("\(reaction.emoji) \(reaction.count)")
                            }
                        }.font(.caption)
                    }.buttonStyle(.plain)
                    .popover(isPresented: $showReactions) {
                        ReactionDetailView(conversationId: message.conversationId, messageId: message.id, reactions: message.reactions)
                    }
                }
                HStack(spacing: 6) {
                    Text(message.date, style: .time)
                    if message.menu.starred { Image(systemName: "star.fill") }
                    if message.menu.pinned { Image(systemName: "pin.fill") }
                    if message.isMine { Text(status) }
                }.font(.caption2).foregroundColor(.secondary)
            }
            .padding(10)
            .background(message.isMine ? Color.accentColor.opacity(0.14) : ChatPalette.incoming)
            .cornerRadius(10)
            .contextMenu { actions }
            if !message.isMine { Spacer(minLength: 40) }
        }
    }

    @ViewBuilder private var content: some View {
        switch message.kind {
        case .photo(let url, let width, let height):
            PhotoView(url: url, width: width, height: height, conversationId: message.conversationId,
                      messageId: message.id, senderName: message.senderName, date: message.date,
                      encrypted: message.isE2EE || url?.query?.contains("e2esession") == true)
        case .video(let thumbnail, let duration, let url):
            VideoThumb(thumbnail: thumbnail, duration: duration, url: url, conversationId: message.conversationId,
                       messageId: message.id, senderName: message.senderName, date: message.date,
                       encrypted: message.isE2EE || url?.query?.contains("e2esession") == true)
        case .file(let name, let size, let url):
            MontereyFileCard(name: name, size: size, url: url, encrypted: message.isE2EE || url?.query?.contains("e2esession") == true)
        case .call(let video, let missed, let duration, let title, let detail):
            VStack(alignment: .leading, spacing: 5) {
                Label(title.isEmpty ? (video ? "Cuộc gọi video" : "Cuộc gọi thoại") : title,
                      systemImage: video ? "video" : "phone")
                    .foregroundColor(missed ? .red : .primary)
                Text(detail.isEmpty ? (missed ? "Cuộc gọi nhỡ" : (duration > 0 ? "\(duration / 60):\(String(format: "%02d", duration % 60))" : "Đã kết thúc")) : detail)
                    .font(.caption).foregroundColor(.secondary)
                if let button = message.cardButtons.first(where: { $0.ref == "call:back" }) {
                    Button(button.label) { engine.startCall(to: message.conversationId, video: video) }
                        .disabled(!button.enabled || !engine.canCall || engine.call.busy)
                        .help(engine.call.helperProblem ?? (video ? "Gọi lại video" : "Gọi lại"))
                }
            }
        case .poll(let poll): PollMessageView(poll: poll, message: message)
        case .contactCard(let card):
            VStack(alignment: .leading, spacing: 6) {
                HStack { RemoteAvatar(url: card.avatar, name: card.name, size: 36); Text(card.name).font(.headline) }
                if !card.phone.isEmpty { Text(card.phone) }
                Button("Xem danh thiếp") {
                    center.profile = ProfileRequest(uid: card.uid, conversationId: message.conversationId, name: card.name,
                                                    avatar: card.avatar, phone: card.phone, isOfficialAccount: card.isOfficialAccount, origin: .card)
                }.disabled(card.uid.isEmpty)
            }
        case .ecard(let card) where card.style == .reminder: ReminderCardView(card: card)
        case .ecard(let card):
            VStack(alignment: .leading) { Text(card.title).font(.headline); Text(card.description) }
        case .sticker(let url), .gif(let url):
            RemoteImage(url: url, contentMode: .fit, maxPixelSize: 360, animated: true) { Text("[Nhãn dán]") }.frame(width: 150, height: 150)
        case .link(let title, let url, _, let description, _):
            VStack(alignment: .leading) {
                Button(title.isEmpty ? (url?.absoluteString ?? "Liên kết") : title) { cardActions.openLink(url) }.buttonStyle(.link)
                if !description.isEmpty { Text(description).lineLimit(3) }
                if !message.text.isEmpty { selectableText(message.text) }
            }
        default: selectableText(bodyText).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var actions: some View {
        if message.kind != .recalled {
            Button("Trả lời") { reply(message) }
            Menu("Biểu cảm") {
                ForEach(["❤️", "👍", "😆", "😮", "😢", "😡"], id: \.self) { emoji in
                    Button(emoji) { engine.react(emoji, to: message.id, in: message.conversationId) }
                }
            }
        }
        if let text = message.copyableText ?? message.caption {
            Button("Sao chép") { engine.copyText(text, in: message.conversationId) }.disabled(message.menu.isProtected)
        }
        if case .photo = message.kind { Button("Sao chép hình ảnh") { engine.copyPhoto(message) }.disabled(message.menu.isProtected) }
        if message.menu.forward != .hidden { Button("Chia sẻ") { engine.requestForward(message) }.disabled(message.menu.forward == .blocked) }
        if let star = message.menu.star {
            Button(message.menu.starred ? "Bỏ đánh dấu" : "Đánh dấu") { engine.setStarred(message, !message.menu.starred) }.disabled(star == .blocked)
        }
        if message.menu.pin || message.menu.pinned {
            Button(message.menu.pinned ? "Bỏ ghim" : "Ghim tin nhắn") {
                if message.menu.pinned { engine.requestUnpin(message) } else { engine.pin(message) }
            }
        }
        if message.menu.recall, message.kind != .recalled { Button("Thu hồi", role: .destructive) { engine.recall(message) } }
        if let deletion = message.menu.delete {
            Button(deletion == .forMe ? "Xóa chỉ ở phía tôi" : "Xóa", role: .destructive) { engine.deleteForMe(message) }
        }
    }
    @ViewBuilder private func selectableText(_ text: String) -> some View {
        if message.menu.isProtected { Text(text) }
        else { Text(text).textSelection(.enabled) }
    }
    private var bodyText: String {
        if message.kind == .recalled { return "Tin nhắn đã được thu hồi" }
        if !message.text.isEmpty { return message.text }
        switch message.kind {
        case .text: return ""
        case .photo: return "[Hình ảnh]"
        case .video: return "[Video]"
        case .voice: return "[Tin nhắn thoại]"
        case .file(let name, _, _): return "[Tệp] \(name)"
        case .placeholder(_, let text), .notice(_, let text): return text
        default: return "[Tin nhắn]"
        }
    }
    private var status: String {
        switch message.status {
        case .sending: return "Đang gửi…"
        case .sent: return "Đã gửi"
        case .delivered: return "Đã nhận"
        case .seen: return "Đã xem"
        case .failed: return "Gửi thất bại"
        }
    }
}
