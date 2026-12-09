import XCTest
import Foundation
@testable import Olaz

/// `ChatMessage.Kind(json:)` fed with JSON shaped exactly like `mapContent` in chat-adapter.js emits it.
final class MessageKindTests: XCTestCase {
    private func kind(_ json: String) throws -> ChatMessage.Kind {
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return ChatMessage.Kind(json: object)
    }

    func testLinkCard() throws {
        let k = try kind(#"{"type":"link","title":"Hay","url":"https://x.vn/a","thumbnail":"https://img/t.jpg","description":"Mô tả","source":"vnexpress.net"}"#)
        XCTAssertTrue(k == .link(title: "Hay", url: URL(string: "https://x.vn/a"), thumbnail: URL(string: "https://img/t.jpg"), description: "Mô tả", source: "vnexpress.net"))
        // The old shape (no description / source) still parses.
        XCTAssertTrue(try kind(#"{"type":"link","title":"T","url":"","thumbnail":""}"#) == .link(title: "T", url: nil, thumbnail: nil))
    }

    func testContactCard() throws {
        let k = try kind(#"{"type":"contactCard","name":"Lan","uid":"2","avatar":"https://t/a.jpg","phone":"09123","qr":"https://q","oaLink":"","isOA":false}"#)
        guard case .contactCard(let card) = k else { XCTFail("not a contact card"); return }
        XCTAssertTrue(card.name == "Lan" && card.uid == "2" && card.phone == "09123")
        XCTAssertTrue(card.avatar == URL(string: "https://t/a.jpg") && card.qr == URL(string: "https://q"))
        XCTAssertTrue(!card.isOfficialAccount)
        // A bare {type, name} (previous contract) still gives a card.
        XCTAssertTrue(try kind(#"{"type":"contactCard","name":"A"}"#) == .contactCard(.init(name: "A")))
        guard case .contactCard(let oa) = try kind(#"{"type":"contactCard","name":"Shop","uid":"o1","oaLink":"zalo.me/s/x","isOA":true}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(oa.isOfficialAccount && oa.oaLink == "zalo.me/s/x")
    }

    func testCalls() throws {
        let missed = try kind(#"{"type":"call","video":true,"missed":true,"duration":0,"title":"Bạn bị nhỡ","detail":"Cuộc gọi video"}"#)
        XCTAssertTrue(missed == .call(video: true, missed: true, duration: 0, title: "Bạn bị nhỡ", detail: "Cuộc gọi video"))
        XCTAssertTrue(try kind(#"{"type":"call","video":false,"missed":false,"duration":125}"#) == .call(video: false, missed: false, duration: 125))
    }

    func testLocationNeedsValidCoordinates() throws {
        guard case .location(let ok) = try kind(#"{"type":"location","title":"Nhà","address":"123 ABC","hasCoordinates":true,"latitude":10.77,"longitude":106.7,"thumbnail":""}"#) else { XCTFail("no location"); return }
        XCTAssertTrue(ok.title == "Nhà" && ok.address == "123 ABC")
        XCTAssertTrue(ok.coordinate == .init(latitude: 10.77, longitude: 106.7))
        XCTAssertTrue(ok.mapURL?.absoluteString == "https://maps.google.com/maps?q=10.77,106.7&z=14&t=m")
        guard case .location(let none) = try kind(#"{"type":"location","title":"","address":"","hasCoordinates":false,"latitude":0,"longitude":0,"thumbnail":""}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(none.coordinate == nil && none.mapURL == nil)
        guard case .location(let bad) = try kind(#"{"type":"location","hasCoordinates":true,"latitude":123,"longitude":0}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(bad.coordinate == nil)
    }

    func testEcards() throws {
        guard case .ecard(let banner) = try kind(#"{"type":"ecard","style":"banner","image":"https://bg","thumb":"https://av","title":"Hi","description":"D","actions":["Gửi","Xem",""],"avatars":[],"reminderTitle":"","reminderStart":0,"reminderRepeat":""}"#) else { XCTFail("no ecard"); return }
        XCTAssertTrue(banner.style == .banner && banner.title == "Hi" && banner.actions == ["Gửi", "Xem"])
        XCTAssertTrue(banner.image == URL(string: "https://bg") && banner.reminderStart == nil)
        guard case .ecard(let friend) = try kind(#"{"type":"ecard","style":"friend","image":"","title":"Bạn và Lan đã trở thành bạn","avatars":["https://a/1","https://a/2"]}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(friend.style == .friend && friend.avatars.count == 2 && friend.image == nil)
        guard case .ecard(let reminder) = try kind(#"{"type":"ecard","style":"reminder","reminderTitle":"Họp","reminderStart":1760000000000,"reminderRepeat":"Nhắc theo tuần"}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(reminder.style == .reminder && reminder.reminderTitle == "Họp" && reminder.reminderRepeat == "Nhắc theo tuần")
        XCTAssertTrue(reminder.reminderStart == Date(timeIntervalSince1970: 1_760_000_000))
        // Unknown style falls back to the banner.
        guard case .ecard(let odd) = try kind(#"{"type":"ecard","style":"future"}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(odd.style == .banner)
    }

    func testOaMessageDropsEmptyParts() throws {
        let k = try kind(#"{"type":"oaMessage","parts":[{"header":true,"title":"T","description":"D","thumb":"https://t","url":"https://h"},{"header":false,"title":"C","description":"","thumb":"","url":""},{"header":false,"title":"","thumb":""}]}"#)
        guard case .oaMessage(let parts) = k else { XCTFail("no oa"); return }
        XCTAssertTrue(parts.count == 2)
        XCTAssertTrue(parts[0].isHeader && parts[0].url == URL(string: "https://h") && parts[0].thumb != nil)
        XCTAssertTrue(!parts[1].isHeader && parts[1].url == nil)
    }

    func testPollStickerSetAndZInstant() throws {
        XCTAssertTrue(try kind(#"{"type":"poll","question":"Ăn gì?","header":"Lan đã tạo bình chọn","anonymous":false}"#) == .poll(.init(question: "Ăn gì?", header: "Lan đã tạo bình chọn")))
        XCTAssertTrue(try kind(#"{"type":"stickerSet","title":"Mèo","thumb":"https://s"}"#) == .stickerSet(title: "Mèo", thumbnail: URL(string: "https://s")))
        XCTAssertTrue(try kind(#"{"type":"zinstant","title":"","text":"Xin chào Lan","thumb":""}"#) == .zinstant(title: "", text: "Xin chào Lan", thumbnail: nil))
    }

    func testNoticesAndPlaceholders() throws {
        XCTAssertTrue(try kind(#"{"type":"notice","symbol":"checklist","text":"Việc cần làm"}"#) == .notice(symbol: "checklist", text: "Việc cần làm"))
        XCTAssertTrue(try kind(#"{"type":"notice","text":"x"}"#) == .notice(symbol: "info.circle", text: "x"))
        XCTAssertTrue(try kind(#"{"type":"placeholder","symbol":"lock","text":"Đang chờ tin nhắn này"}"#) == .placeholder(symbol: "lock", text: "Đang chờ tin nhắn này"))
        XCTAssertTrue(ChatMessage.Kind.system.isStandalone && ChatMessage.Kind.notice(symbol: "a", text: "b").isStandalone)
        XCTAssertTrue(!ChatMessage.Kind.text.isStandalone)
        XCTAssertTrue(ChatMessage.Kind.ecard(.init()).isStandalone)
    }

    func testUnknownAndMissingFieldsDegrade() throws {
        XCTAssertTrue(try kind(#"{"type":"hologram","rawType":"9999"}"#) == .unsupported(type: "9999"))
        XCTAssertTrue(try kind(#"{}"#) == .text)
        // Mistyped fields never crash.
        XCTAssertTrue(try kind(#"{"type":"link","title":5,"url":7,"thumbnail":[]}"#) == .link(title: "", url: nil, thumbnail: nil))
        guard case .ecard(let card) = try kind(#"{"type":"ecard","actions":"x","avatars":3,"reminderStart":"soon"}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(card.actions.isEmpty && card.avatars.isEmpty && card.reminderStart == nil)
        XCTAssertTrue(try kind(#"{"type":"call","video":"yes","duration":"long"}"#) == .call(video: false, missed: false, duration: 0))
    }

    func testOnlyWebLinksAreKept() throws {
        for bad in ["file:///etc/passwd", "smb://host/share", "javascript:alert(1)", "zalo://x", "ssh://h", "http://", "mailto:a@b.c"] {
            XCTAssertTrue(WebLink.sanitized(URL(string: bad)) == nil, "\(bad)")
        }
        XCTAssertTrue(WebLink.sanitized(URL(string: "HTTPS://Example.com/a")) != nil)
        XCTAssertTrue(WebLink.sanitized(URL(string: "http://example.com")) != nil)
        XCTAssertTrue(WebLink.sanitized(nil) == nil)
        // Parsing drops unsafe card links so the card is disabled.
        XCTAssertTrue(try kind(#"{"type":"link","title":"T","url":"file:///etc/passwd","thumbnail":""}"#) == .link(title: "T", url: nil, thumbnail: nil))
        guard case .oaMessage(let parts) = try kind(#"{"type":"oaMessage","parts":[{"header":true,"title":"T","url":"smb://h/x"}]}"#) else { XCTFail("no oa"); return }
        XCTAssertTrue(parts.first?.url == nil)
    }

    func testHugeNumbersDoNotTrap() throws {
        XCTAssertTrue(clampedInt(1e300) == 9_000_000_000_000_000)
        XCTAssertTrue(clampedInt(-1e300) == -9_000_000_000_000_000)
        XCTAssertTrue(clampedInt(.nan) == 0 && clampedInt(.infinity) == 0)
        XCTAssertTrue(clampedInt64(1e300) == 9_000_000_000_000_000)
        XCTAssertTrue(try kind(#"{"type":"call","video":false,"missed":false,"duration":1e300}"#) == .call(video: false, missed: false, duration: 9_000_000_000_000_000))
        guard case .photo(_, let w, let h) = try kind(#"{"type":"photo","url":"","width":1e300,"height":-1e300}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(w > 0 && h < 0)
        guard case .file(_, let size, _) = try kind(#"{"type":"file","name":"f","size":1e300,"url":""}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(size == 9_000_000_000_000_000)
        guard case .ecard(let card) = try kind(#"{"type":"ecard","reminderStart":1e300}"#) else { XCTFail("Unexpected message kind"); return }
        XCTAssertTrue(card.reminderStart == nil)
    }
}
