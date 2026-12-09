import XCTest
import Combine
import SwiftUI
@testable import Olaz

@MainActor
final class MessageUpdateTests: XCTestCase {
    private func message(_ id: String, text: String, timestamp: Int) -> [String: Any] {
        ["id": id, "text": text, "date": timestamp, "senderId": "friend", "kind": ["type": "text"]]
    }

    func testReconnectMergesUpdatesWithoutDuplicatesAndRemovesDeletedMessages() {
        let engine = ZaloEngine()
        engine.handleChat(state: ["chat": ["convId": "c", "reset": true, "hasMore": true,
            "messages": [message("b", text: "old", timestamp: 2000)]]])
        engine.handleChat(state: ["chat": ["convId": "c", "messages": [
            message("b", text: "confirmed", timestamp: 2000), message("a", text: "older", timestamp: 1000)]]])
        engine.handleChat(state: ["chat": ["convId": "c", "messages": [message("b", text: "confirmed", timestamp: 2000)]]])
        XCTAssertEqual(engine.messages["c"]?.map(\.id), ["a", "b"])
        XCTAssertEqual(engine.messages["c"]?.last?.text, "confirmed")
        engine.handleChat(state: ["chat": ["convId": "c", "removed": ["a"], "messages": []]])
        XCTAssertEqual(engine.messages["c"]?.map(\.id), ["b"])
        XCTAssertEqual(engine.hasMoreHistory["c"], true)
    }

    func testMessagesUnreadAndTransferPublishForSwiftUI() {
        let engine = ZaloEngine()
        var changes = 0
        let subscription = engine.objectWillChange.sink { changes += 1 }
        engine.handleChat(state: ["chat": ["convId": "c", "messages": [message("m", text: "hello", timestamp: 1000)]]])
        engine.handle(state: ["page": "main", "conversations": [["id": "c", "name": "Friend", "unread": 2]], "reset": true])
        engine.handleTransfer(state: ["transfer": ["phase": "transferring", "progress": 0.5, "syncedConversations": 3]])
        XCTAssertGreaterThanOrEqual(changes, 3)
        XCTAssertEqual(engine.conversations.first?.unread, 2)
        XCTAssertEqual(engine.transfer?.progress, 0.5)
        withExtendedLifetime(subscription) {}
    }

    func testLoginReportsSecondQRAndExpiresOnlyWhileWaitingForScan() {
        let engine = ZaloEngine()
        engine.handle(ZaloMainProcess.Event.loggedOut)
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        engine.handle(state: ["page": "login", "event": "qr2", "qr": "data:image/png;base64," + png.base64EncodedString()])
        guard case .login(let login) = engine.phase else { return XCTFail("Expected QR login") }
        XCTAssertTrue(login.isSecondQR)
        XCTAssertEqual(login.step, .waitingScan)
        XCTAssertEqual(login.qrPNG, png)
        engine.handle(state: ["page": "login", "invalid": true])
        guard case .login(let expired) = engine.phase else { return XCTFail("Expected QR login") }
        XCTAssertEqual(expired.step, .expired)
        engine.handle(ZaloMainProcess.Event.loginSucceeded)
        engine.handle(state: ["page": "login", "invalid": true])
        XCTAssertEqual(engine.phase, .signingIn)
    }

    func testLogoutDropsAccountScopedMessagesAndHistory() {
        let engine = ZaloEngine()
        engine.messages["c"] = []
        engine.hasMoreHistory["c"] = true
        engine.historyTicks["c"] = 1
        engine.openConversationId = "c"
        engine.failedDrafts.stash(ComposerDraft(text: "unsent"), for: "c")
        engine.logOut()
        XCTAssertTrue(engine.messages.isEmpty)
        XCTAssertTrue(engine.hasMoreHistory.isEmpty)
        XCTAssertTrue(engine.historyTicks.isEmpty)
        XCTAssertNil(engine.openConversationId)
        XCTAssertFalse(engine.failedDrafts.has("c"))
    }

    func testGeometryRestoresPartlyVisibleMessageAndIgnoresOffscreenRows() {
        let snapshot = ChatScrollSnapshot.visible(in: [
            "old": CGRect(x: 0, y: -100, width: 400, height: 50),
            "visible": CGRect(x: 0, y: -20, width: 400, height: 60),
            "next": CGRect(x: 0, y: 40, width: 400, height: 80),
            "chat-bottom": CGRect(x: 0, y: 120, width: 400, height: 1)
        ], viewport: 500)
        XCTAssertEqual(snapshot?.id, "visible")
        XCTAssertEqual(snapshot?.offset, -20)
        XCTAssertEqual(snapshot?.anchor(viewport: 500).y ?? 0, -20.0 / 440, accuracy: 0.0001)
    }
}
