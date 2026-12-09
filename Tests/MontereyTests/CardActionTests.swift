import XCTest
import Foundation
@testable import Olaz

/// Parsing of the card-button JSON that card-actions-adapter.js produces / answers with.
final class CardActionTests: XCTestCase {
    private func json(_ text: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
    }

    func testButtonsDropEntriesWithoutRefOrLabel() throws {
        let list = CardButton.list(json: try json(#"[{"ref":"ecard:0","label":" Gửi ","enabled":true,"help":""},{"ref":"","label":"x"},{"ref":"ecard:1","label":"  "},{"ref":"info:2","label":"Xem","enabled":false,"help":"Chưa hỗ trợ"}]"#))
        XCTAssertTrue(list == [
            CardButton(ref: "ecard:0", label: "Gửi", enabled: true),
            CardButton(ref: "info:2", label: "Xem", enabled: false, help: "Chưa hỗ trợ"),
        ])
        // Missing `enabled` means disabled; garbage degrades to nothing.
        XCTAssertTrue(CardButton.list(json: try json(#"[{"ref":"a","label":"B"}]"#)).first?.enabled == false)
        XCTAssertTrue(CardButton.list(json: try json(#""x""#)).isEmpty)
        XCTAssertTrue(CardButton.list(json: nil).isEmpty)
    }

    func testOutcomes() throws {
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"done"}"#)) == .done)
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"effect","effect":{"type":"openChat","id":"g123"}}"#)) == .openChat("g123"))
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"effect","effect":{"type":"openProfile","uid":"42"}}"#)) == .openProfile("42"))
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"effect","effect":{"type":"openURL","url":"https://zalo.me/g/abc"}}"#)) == .openURL(URL(string: "https://zalo.me/g/abc")!))
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"unsupported","text":"Chưa hỗ trợ đặt tên gợi nhớ"}"#)) == .unsupported("Chưa hỗ trợ đặt tên gợi nhớ"))
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"unsupported"}"#)) == .unsupported(CardActionOutcome.defaultUnsupported))
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"locked","text":"Chỉ trưởng/phó nhóm"}"#)) == .locked("Chỉ trưởng/phó nhóm"))
        guard case .failed = CardActionOutcome(json: try json(#"{"status":"not-open"}"#)) else { XCTFail("not-open"); return }
    }

    func testOutcomeNeverOpensUnsafeLinksOrEmptyTargets() throws {
        // Only http(s) links are ever opened, whatever the JS side sends.
        for url in ["file:///etc/passwd", "smb://h/x", "javascript:alert(1)", "zalo://x", ""] {
            let outcome = CardActionOutcome(json: try json(#"{"status":"effect","effect":{"type":"openURL","url":"\#(url)"}}"#))
            XCTAssertTrue(outcome == .unsupported(CardActionOutcome.defaultUnsupported))
        }
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"effect","effect":{"type":"openChat","id":""}}"#)) == .unsupported(CardActionOutcome.defaultUnsupported))
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"effect","effect":{"type":"launch"}}"#)) == .unsupported(CardActionOutcome.defaultUnsupported))
        guard case .failed = CardActionOutcome(json: nil) else { XCTFail("nil"); return }
        guard case .failed = CardActionOutcome(json: try json(#"{"nope":1}"#)) else { XCTFail("shape"); return }
    }

    func testSuggestedStickersKeepOnlyWebImages() throws {
        let list = SuggestedSticker.list(json: try json(#"[{"ref":"stk:1_2","url":"https://s/1.png"},{"ref":"stk:1_3","url":"file:///x.png"},{"ref":"","url":"https://s/2.png"},{"ref":"stk:1_4"}]"#))
        XCTAssertTrue(list == [SuggestedSticker(ref: "stk:1_2", url: URL(string: "https://s/1.png")!)])
    }

    func testContactProfileAndFriendPrep() throws {
        let profile = try XCTUnwrap(ContactProfile(json: try json(#"{"uid":"7","name":"Lan","zaloName":"lan.z","avatar":"https://a/1.jpg","bio":"hi","isSelf":false,"isFriend":true}"#)))
        XCTAssertTrue(profile == ContactProfile(uid: "7", name: "Lan", zaloName: "lan.z", avatar: URL(string: "https://a/1.jpg"), bio: "hi", isSelf: false, isFriend: true))
        XCTAssertTrue(ContactProfile(json: try json(#"{"name":"x"}"#)) == nil)
        XCTAssertTrue(ContactProfile(json: nil) == nil)

        let ready = FriendRequestPrep(json: try json(#"{"state":"ready","defaultMessage":"Xin chào","maxMessage":150}"#))
        XCTAssertTrue(ready == FriendRequestPrep(state: .ready, defaultMessage: "Xin chào", maxMessage: 150))
        XCTAssertTrue(FriendRequestPrep(json: try json(#"{"state":"requested"}"#)).state == .requested)
        XCTAssertTrue(FriendRequestPrep(json: try json(#"{"state":"self"}"#)).state == .me)
        // Unknown / missing state is an error (the form is never shown); an absurd limit is capped.
        XCTAssertTrue(FriendRequestPrep(json: try json(#"{"state":"weird"}"#)).state == .error)
        XCTAssertTrue(FriendRequestPrep(json: nil).state == .error)
        XCTAssertTrue(FriendRequestPrep(json: try json(#"{"state":"ready","maxMessage":1e300}"#)).maxMessage == 500)
    }

    func testOaPartCarriesWhyItIsInert() throws {
        let object = try XCTUnwrap(try json(#"{"type":"oaMessage","parts":[{"header":false,"title":"Ưu đãi","url":"","help":"Chưa hỗ trợ trên ứng dụng này"}]}"#) as? [String: Any])
        guard case .oaMessage(let parts) = ChatMessage.Kind(json: object) else { XCTFail("no oa"); return }
        XCTAssertTrue(parts.first?.help == "Chưa hỗ trợ trên ứng dụng này")
        XCTAssertTrue(parts.first?.url == nil)
    }

    func testClipboardAndErrorOutcomes() throws {
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"effect","effect":{"type":"copy","text":"0912"}}"#)) == .copy("0912"))
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"effect","effect":{"type":"copy","text":""}}"#)) == .unsupported(CardActionOutcome.defaultUnsupported))
        // A plain error keeps the adapter's own explanation (e.g. group lock state unknown, timeout).
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"error","text":"Hết thời gian chờ phản hồi."}"#)) == .failed("Hết thời gian chờ phản hồi."))
        XCTAssertTrue(CardActionOutcome(json: try json(#"{"status":"error"}"#)) == .failed("Không thực hiện được thao tác."))
    }

    func testProfileKnowsOfficialAccounts() throws {
        let oa = try XCTUnwrap(ContactProfile(json: try json(#"{"uid":"9","name":"Shop","isOA":true}"#)))
        XCTAssertTrue(oa.isOfficialAccount)
        XCTAssertTrue(try XCTUnwrap(ContactProfile(json: try json(#"{"uid":"9","name":"Shop"}"#))).isOfficialAccount == false)
    }

    func testReminderSnapshot() throws {
        let invite = try XCTUnwrap(ReminderSnapshot(json: try json(#"{"variant":"invite","title":"Họp","start":1760000000000,"repeat":"Nhắc theo tuần","creatorName":"Lan","onlyMe":false,"isGroup":true,"mine":"","pending":"","canRsvp":true,"canView":true,"deleted":false,"sig":"s1"}"#)))
        XCTAssertTrue(invite.variant == .invite && invite.isDrawn)
        XCTAssertTrue(invite.showsRsvpButtons && !invite.showsRsvpStatus)
        XCTAssertTrue(invite.start == Date(timeIntervalSince1970: 1_760_000_000))
        let answered = try XCTUnwrap(ReminderSnapshot(json: try json(#"{"variant":"invite","isGroup":true,"canRsvp":true,"mine":"accept","sig":"s2"}"#)))
        XCTAssertTrue(answered.mine == .accept && answered.showsRsvpStatus && !answered.showsRsvpButtons)
        // Not answerable: deleted, only-me, 1-1, or the controller says no.
        for odd in [#"{"variant":"invite","isGroup":true,"canRsvp":true,"deleted":true}"#, #"{"variant":"invite","isGroup":true,"canRsvp":true,"onlyMe":true}"#,
                    #"{"variant":"invite","isGroup":false,"canRsvp":true}"#, #"{"variant":"invite","isGroup":true,"canRsvp":false}"#] {
            XCTAssertTrue(try XCTUnwrap(ReminderSnapshot(json: try json(odd))).showsRsvpButtons == false)
        }
        // Official hidden / pending draw nothing: not "drawn", so the static card stays. Unknown variants degrade to hidden.
        XCTAssertTrue(try XCTUnwrap(ReminderSnapshot(json: try json(#"{"variant":"hidden","sig":"hidden"}"#))).isDrawn == false)
        XCTAssertTrue(try XCTUnwrap(ReminderSnapshot(json: try json(#"{"variant":"pending"}"#))).isDrawn == false)
        XCTAssertTrue(try XCTUnwrap(ReminderSnapshot(json: try json(#"{"variant":"future"}"#))).variant == .hidden)
        XCTAssertTrue(try XCTUnwrap(ReminderSnapshot(json: try json(#"{"variant":"alert","start":1e300}"#))).start == nil)
        XCTAssertTrue(ReminderSnapshot(json: nil) == nil)
    }

    func testFriendRequestMessageIsCutByUTF16() {
        // The official limit counts JS string units; an emoji is two.
        XCTAssertTrue("abcdef".prefixUTF16(3) == "abc")
        XCTAssertTrue("a😀b".prefixUTF16(2) == "a")
        XCTAssertTrue("a😀b".prefixUTF16(3) == "a😀")
        XCTAssertTrue("ngắn".prefixUTF16(150) == "ngắn")
        XCTAssertTrue("".prefixUTF16(0) == "")
    }
}
