import Foundation

enum SidebarDestination: Hashable {
    /// The official default list tab ("Ưu tiên" with the Khác feature on, "Tất cả" without it); Olaz calls it
    /// "Tin nhắn" (`ConversationExtras.inboxTitle`).
    case inbox
    /// Official "Khác" tab (only offered while `ConversationExtras.archivedEnabled`).
    case other
    /// Official "Chưa đọc" tab.
    case unread
    /// The stranger folder (`ConversationExtras.strangerFolderIds`).
    case strangers
    /// Hidden chats: listed only after the PIN was entered.
    case hidden
    /// A "Phân loại" label (official label filter on the default tab). Picked from the label button of the list column;
    /// the sidebar has no row for it and keeps highlighting "Tin nhắn".
    case label(String)
    /// "Cloud của tôi": the self conversation, opened in the inbox list.
    case myCloud
    case zcloud
    case friends, groups, requests, addFriend

    /// Destinations whose content column is a conversation list and whose detail is a chat.
    var isConversationList: Bool {
        switch self {
        case .inbox, .other, .unread, .strangers, .hidden, .label, .myCloud: return true
        case .zcloud, .friends, .groups, .requests, .addFriend: return false
        }
    }

    /// The sidebar row this destination belongs to: a label filter is a view of the inbox.
    var sidebarRow: SidebarDestination {
        if case .label = self { return .inbox } else { return self }
    }

    /// For the engine log: never a label id or conversation id in full.
    var logName: String {
        switch self {
        case .label: return "label"
        default: return "\(self)"
        }
    }

    var isContacts: Bool {
        switch self {
        case .friends, .groups, .requests, .addFriend: return true
        default: return false
        }
    }

    /// The official ConvListController filter this destination shows, nil when it is not a controller list
    /// (stranger folder and hidden chats are computed in Swift; contacts / zCloud have no list filter).
    func officialFilter(defaultTab: ConversationTypeFilter) -> (tab: ConversationTypeFilter, labelIds: [String])? {
        switch self {
        case .inbox, .myCloud: return (defaultTab, [])
        case .other: return (.other, [])
        case .unread: return (.unread, [])
        case .label(let id): return (defaultTab, [id])
        case .strangers, .hidden, .zcloud, .friends, .groups, .requests, .addFriend: return nil
        }
    }
}

