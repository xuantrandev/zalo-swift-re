import XCTest
@testable import Olaz

/// The inbox is "Tin nhắn" in Olaz's own UI while the official ConvListController filters stay untouched, and a label
/// filter is a view of the inbox (the sidebar has no rows for labels).
final class InboxNamingTests: XCTestCase {
    func testDefaultListIsAlwaysTinNhan() {
        XCTAssertTrue(ConversationExtras.inboxTitle == "Tin nhắn")
        for archivedEnabled in [true, false] {
            var extras = ConversationExtras()
            extras.archivedEnabled = archivedEnabled
            XCTAssertTrue(extras.defaultTab.title == "Tin nhắn")
        }
        XCTAssertTrue(ConversationTypeFilter.other.title == "Khác")
        XCTAssertTrue(ConversationTypeFilter.unread.title == "Chưa đọc")
    }

    func testOfficialFilterMappingIsUnchanged() {
        var extras = ConversationExtras()
        XCTAssertTrue(extras.defaultTab == .all)
        extras.archivedEnabled = true
        XCTAssertTrue(extras.defaultTab == .focused)
        let focused = SidebarDestination.inbox.officialFilter(defaultTab: .focused)
        XCTAssertTrue(focused?.tab == .focused && focused?.labelIds == [])
        let label = SidebarDestination.label("7").officialFilter(defaultTab: .focused)
        XCTAssertTrue(label?.tab == .focused && label?.labelIds == ["7"])
    }

    func testLabelFilterBelongsToTheInboxRow() {
        XCTAssertTrue(SidebarDestination.label("7").sidebarRow == .inbox)
        XCTAssertTrue(SidebarDestination.inbox.sidebarRow == .inbox)
        XCTAssertTrue(SidebarDestination.other.sidebarRow == .other)
        XCTAssertTrue(SidebarDestination.groups.sidebarRow == .groups)
    }

    func testFilteringLabelResolvesOnlyExistingLabels() {
        var extras = ConversationExtras()
        extras.labels = [.init(id: "7", name: "Gia đình", colorHex: "#4BC377", convIds: ["a"])]
        XCTAssertTrue(extras.label(filteredBy: .label("7"))?.name == "Gia đình")
        // A deleted label (the shell falls back to the inbox right after) resolves to nothing.
        XCTAssertTrue(extras.label(filteredBy: .label("8")) == nil)
        XCTAssertTrue(extras.label(filteredBy: .inbox) == nil)
    }
}
