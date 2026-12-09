import XCTest
import SwiftUI
import AppKit
@testable import Olaz

final class ComposerInputTests: XCTestCase {
    private final class ComposingTextView: NSTextView {
        var composing = false
        override func hasMarkedText() -> Bool { composing }
    }

    @MainActor func testReturnDoesNotSendWhileVietnameseCompositionIsMarked() {
        var sent = 0
        let field = ComposerTextView(text: .constant("Tiếng Việt"), mentions: .constant([]), height: .constant(40), focusTick: 0, onSend: { sent += 1 })
        let coordinator = field.makeCoordinator()
        let textView = ComposingTextView()
        textView.composing = true
        XCTAssertFalse(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(sent, 0)
        textView.composing = false
        XCTAssertTrue(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertEqual(sent, 1)
    }

    @MainActor func testRestoredDraftWaitsForIMEAndKeepsComposedTextAndMentionOffsets() {
        var text = "abc"
        var mentions: [Mention] = []
        let field = ComposerTextView(text: Binding(get: { text }, set: { text = $0 }), mentions: Binding(get: { mentions }, set: { mentions = $0 }), height: .constant(40), focusTick: 0, onSend: {})
        let coordinator = field.makeCoordinator()
        let textView = ComposingTextView()
        textView.string = "Tiếng Việt"
        coordinator.deferExternal(base: "abc", text: "abc\n@An", mentions: [Mention(uid: "an", pos: 4, len: 3)])
        textView.composing = true
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        XCTAssertEqual(text, "abc")
        textView.composing = false
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
        XCTAssertEqual(text, "Tiếng Việt\n@An")
        XCTAssertEqual(mentions, [Mention(uid: "an", pos: 11, len: 3)])
    }
}
