import Foundation

struct ChatRow: Identifiable {
    enum Kind {
        case day(Date)
        case message(ChatMessage, first: Bool, last: Bool, status: Bool)
    }
    /// Prefix of a day separator's id; the rest is the id of the day's first message.
    static let dayPrefix = "day-"
    let id: String
    let kind: Kind

    /// The row to bring back to the top after older history was prepended: the row that was there, unless it is gone. A
    /// day separator is keyed by the day's first message, so older messages of that same day replace it; its message
    /// stays.
    static func restoreTarget(_ saved: String?, fallback: String, in rows: [ChatRow]) -> String {
        guard let saved else { return fallback }
        if rows.contains(where: { $0.id == saved }) { return saved }
        if saved.hasPrefix(dayPrefix) {
            let message = String(saved.dropFirst(dayPrefix.count))
            if rows.contains(where: { $0.id == message }) { return message }
        }
        return fallback
    }
}

