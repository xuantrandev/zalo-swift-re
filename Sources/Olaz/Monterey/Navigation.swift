import Foundation

/// All ordinary search surfaces take the engine's visible lists, which exclude hidden chats.
enum MontereyNavigation {
    static func matches(_ text: String, query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return needle.isEmpty || ZaloEngine.contactFold(text).contains(ZaloEngine.contactFold(needle))
    }

    static func rows(_ conversations: [ZaloEngine.ConversationSummary], destination: SidebarDestination,
                     query: String, extras: ConversationExtras, actions: ConversationActionsState) -> [ZaloEngine.ConversationSummary] {
        let folder = Set(extras.strangerFolderIds)
        return conversations.filter { conversation in
            let id = conversation.id
            guard id != ConversationExtras.strangerBoxId, !actions.isHidden(id), matches(conversation.displayName, query: query) else { return false }
            switch destination {
            case .hidden: return false
            case .strangers: return folder.contains(id)
            case .unread: return conversation.unread > 0 || actions.hasUnreadMark(id)
            case .other: return actions.flags(for: id).contains(.archived) && !folder.contains(id)
            case .label(let label): return extras.labelByConversation[id] == label && !folder.contains(id)
            default: return !folder.contains(id) && (!extras.archivedEnabled || !actions.flags(for: id).contains(.archived))
            }
        }
    }

    static func contactConversation(_ id: String, contacts: ContactsState) -> ZaloEngine.ConversationSummary? {
        if let friend = contacts.friends.first(where: { $0.id == id }) {
            return ZaloEngine.ConversationSummary(id: id, isGroup: false, name: friend.name, avatar: friend.avatar, pinned: false, members: 0, unread: 0)
        }
        if let group = contacts.groups.first(where: { $0.id == id }) {
            return ZaloEngine.ConversationSummary(id: id, isGroup: true, name: group.name, avatar: group.avatar, pinned: false, members: group.members, unread: 0)
        }
        // A notification or newly found contact may arrive before the conversation snapshot.
        return ZaloEngine.ConversationSummary(id: id, isGroup: id.hasPrefix("g"), name: "", pinned: false, members: 0, unread: 0)
    }
}
