import XCTest
@testable import Olaz

final class NavigationTests: XCTestCase {
    private func conversation(_ id: String, _ name: String, unread: Int = 0) -> ZaloEngine.ConversationSummary {
        ZaloEngine.ConversationSummary(id: id, isGroup: false, name: name, pinned: false, members: 0, unread: unread)
    }

    func testSearchFoldsVietnameseAndNeverIncludesHiddenOrStrangerPseudoRow() {
        let conversations = [conversation("a", "Nguyễn Ánh"), conversation("h", "Ánh bí mật"), conversation("stranger_box", "Ánh")]
        var actions = ConversationActionsState()
        actions.hiddenIds = ["h"]
        let rows = MontereyNavigation.rows(conversations, destination: .inbox, query: "anh", extras: ConversationExtras(), actions: actions)
        XCTAssertEqual(rows.map(\.id), ["a"])
        XCTAssertTrue(MontereyNavigation.rows(conversations, destination: .hidden, query: "", extras: ConversationExtras(), actions: actions).isEmpty)
    }

    func testMailboxFiltersUseStrangerArchiveLabelAndManualUnreadState() {
        let conversations = [conversation("a", "A"), conversation("b", "B", unread: 2), conversation("s", "Stranger"), conversation("u", "Unread mark")]
        var actions = ConversationActionsState()
        actions.flags = ["b": [.archived], "u": [.unreadMark]]
        var extras = ConversationExtras()
        extras.archivedEnabled = true
        extras.strangerFolderIds = ["s"]
        extras.labelByConversation = ["a": "work"]
        func ids(_ destination: SidebarDestination) -> [String] {
            MontereyNavigation.rows(conversations, destination: destination, query: "", extras: extras, actions: actions).map(\.id)
        }
        XCTAssertEqual(ids(.inbox), ["a", "u"])
        XCTAssertEqual(ids(.other), ["b"])
        XCTAssertEqual(ids(.unread), ["b", "u"])
        XCTAssertEqual(ids(.strangers), ["s"])
        XCTAssertEqual(ids(.label("work")), ["a"])
    }

    @MainActor func testContactsAndConversationUpdatesPublishAndHiddenChatsStayOutOfNavigation() {
        let engine = ZaloEngine()
        engine.handleConversationActions(state: ["convActions": ["hidden": ["enabled": true, "hasPin": true, "ids": ["hidden"]]]])
        engine.handleContacts(state: ["contacts": ["friends": [
            ["id": "visible", "name": "An"], ["id": "hidden", "name": "Private"]
        ], "received": [["id": "new", "name": "New friend", "message": "Hello"]], "pendingRequestCount": 1]])
        XCTAssertEqual(engine.visibleFriends.map(\.id), ["visible"])
        XCTAssertEqual(engine.contacts.received.map(\.id), ["new"])
        XCTAssertTrue(engine.isConversationLocked("hidden"))
        engine.unlockHiddenConversation("hidden")
        XCTAssertFalse(engine.isConversationLocked("hidden"))
        engine.conversationUI.relock()
        XCTAssertTrue(engine.isConversationLocked("hidden"))
        engine.handleContacts(state: ["contacts": ["friends": [["id": "new", "name": "Accepted"]], "received": []]])
        XCTAssertEqual(engine.visibleFriends.map(\.id), ["new"])
        XCTAssertTrue(engine.contacts.received.isEmpty)
    }
}

final class MontereyPrivacyTests: XCTestCase {
    @MainActor func testClearingPINSearchInvalidatesAnEarlierLookup() async {
        let engine = ZaloEngine()
        let generation = engine.conversationUI.beginPinSearch()
        engine.conversationUI.setPinSearch(["private"])
        let answer = await engine.hiddenConversations(matching: "")
        XCTAssertNil(answer)
        XCTAssertNotEqual(engine.conversationUI.pinSearchGeneration, generation)
        XCTAssertTrue(engine.conversationUI.pinSearchIds.isEmpty)
    }

    @MainActor func testRelockInvalidatesPendingPINLookupAndDropsResults() {
        let ui = ConversationActionUI()
        let generation = ui.beginPinSearch()
        ui.setPinSearch(["private"])
        ui.unlock("private")
        ui.relock()
        XCTAssertNotEqual(ui.pinSearchGeneration, generation)
        XCTAssertTrue(ui.pinSearchIds.isEmpty)
        XCTAssertNil(ui.unlockedId)
        let next = ui.beginPinSearch()
        ui.reset()
        XCTAssertNotEqual(ui.pinSearchGeneration, next)
    }
}
