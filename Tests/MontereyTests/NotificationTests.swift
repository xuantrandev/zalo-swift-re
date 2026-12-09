import XCTest
import Foundation
@testable import Olaz

final class NotificationTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        return c
    }

    private func date(_ string: String) -> Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: string)!
    }

    // MARK: mute expiry

    func testMuteDurationExpiry() {
        let now = date("2026-10-26T10:15:00+07:00")
        XCTAssertTrue(MuteDuration.oneHour.expiry(from: now, calendar: calendar) == now.addingTimeInterval(3600))
        XCTAssertTrue(MuteDuration.fourHours.expiry(from: now, calendar: calendar) == now.addingTimeInterval(4 * 3600))
        XCTAssertTrue(MuteDuration.untilReopened.expiry(from: now, calendar: calendar) == nil)
        // Past 8:00 → tomorrow 8:00.
        XCTAssertTrue(MuteDuration.until8AM.expiry(from: now, calendar: calendar) == date("2026-10-27T08:00:00+07:00"))
        // Before 8:00 → today 8:00.
        let early = date("2026-10-26T05:30:00+07:00")
        XCTAssertTrue(MuteDuration.until8AM.expiry(from: early, calendar: calendar) == date("2026-10-26T08:00:00+07:00"))
        // Exactly 8:00 → next day (official: `getTime() <= now` rolls over).
        let exact = date("2026-10-26T08:00:00+07:00")
        XCTAssertTrue(MuteDuration.until8AM.expiry(from: exact, calendar: calendar) == date("2026-10-27T08:00:00+07:00"))
    }

    func testMuteDurationModesMatchOfficialMenu() {
        XCTAssertTrue(MuteDuration.allCases.map(\.rawValue) == [1, 2, 3, 4])
    }

    func testMuteInfoActivity() {
        let now = date("2026-10-26T10:00:00+07:00")
        let start = now.timeIntervalSince1970
        let timed = MuteInfo(startTime: start - 600, duration: 3600)
        XCTAssertTrue(timed.isActive(at: now))
        XCTAssertTrue(timed.until == Date(timeIntervalSince1970: start + 3000))
        XCTAssertTrue(!MuteInfo(startTime: start - 7200, duration: 3600).isActive(at: now))
        let forever = MuteInfo(startTime: 1_685_096_585, duration: -1)
        XCTAssertTrue(forever.isIndefinite && forever.isActive(at: now) && forever.until == nil)
    }

    func testMuteDescription() {
        let now = date("2026-10-26T10:00:00+07:00")
        let sameDay = MuteInfo(startTime: now.timeIntervalSince1970, duration: 3600)
        XCTAssertTrue(sameDay.description(now: now, calendar: calendar) == "Cho đến 11:00")
        let nextDay = MuteInfo(startTime: now.timeIntervalSince1970, duration: 22 * 3600)
        XCTAssertTrue(nextDay.description(now: now, calendar: calendar) == "Cho đến 08:00 ngày 27/10")
        XCTAssertTrue(MuteInfo(startTime: 0, duration: -1).description(now: now, calendar: calendar) == "Cho đến khi được mở lại")
    }

    // MARK: settings snapshot

    func testSettingsSnapshot() {
        var state = NotificationSettingsState()
        XCTAssertTrue(!state.isLoaded)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        state.apply(settings: [
            "kind": "settings", "enabled": false, "sound": true, "hasSoundSetting": true,
            "mutes": [
                ["id": "123", "startTime": 1_799_990_000, "duration": 3600],     // expired
                ["id": "g456", "startTime": 1_799_999_000, "duration": 3600],    // active (timed)
                ["id": "789", "startTime": 1_685_096_585, "duration": -1],       // until reopened
                ["startTime": 1, "duration": 1],                                   // no id → ignored
            ],
        ])
        XCTAssertTrue(state.isLoaded && !state.enabled && state.sound && state.hasSoundSetting)
        XCTAssertTrue(state.mutes.count == 3)
        XCTAssertTrue(!state.isMuted("123", now: now))
        XCTAssertTrue(state.isMuted("g456", now: now))
        XCTAssertTrue(state.isMuted("789", now: now))
        XCTAssertTrue(!state.isMuted("000", now: now))
        XCTAssertTrue(state.activeMutes(now: now).map(\.id) == ["789", "g456"])
    }

    // MARK: IPC payload

    func testParsesElectronNotificationArguments() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]).base64EncodedString()
        let request = try XCTUnwrap(NativeNotificationRequest.parse([
            "Nhóm Gia đình", ["body": "Mẹ: ăn cơm chưa", "tag": "g12345", "silent": true, "icon": "data:image/png;base64,\(png)"],
        ]))
        XCTAssertTrue(request.title == "Nhóm Gia đình")
        XCTAssertTrue(request.body == "Mẹ: ăn cơm chưa")
        XCTAssertTrue(request.tag == "g12345")
        XCTAssertTrue(request.silent)
        XCTAssertTrue(request.icon == .inline(Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])))
    }

    func testParsesIconKinds() {
        XCTAssertTrue(NativeNotificationRequest.parseIcon("https://s120-ava-talk.zadn.vn/a/b/c") == .remote(URL(string: "https://s120-ava-talk.zadn.vn/a/b/c")!))
        XCTAssertTrue(NativeNotificationRequest.parseIcon("assets/avatar_stranger_notif.5b53.png?v=1") == .bundled("assets/avatar_stranger_notif.5b53.png"))
        XCTAssertTrue(NativeNotificationRequest.parseIcon("") == nil)
        XCTAssertTrue(NativeNotificationRequest.parseIcon("data:image/png;base64,@@@") == nil)
        XCTAssertTrue(NativeNotificationRequest.parseIcon("file:///etc/passwd") == nil)
    }

    func testTagMayBeNumberAndDefaultsAreSafe() throws {
        let numeric = try XCTUnwrap(NativeNotificationRequest.parse(["Tên", ["body": "xin chào", "tag": NSNumber(value: 42)]]))
        XCTAssertTrue(numeric.tag == "42" && !numeric.silent && numeric.icon == nil)
        XCTAssertTrue(NativeNotificationRequest.parse([]) == nil)
        XCTAssertTrue(NativeNotificationRequest.parse(["", [:]]) == nil)
        let titleOnly = NativeNotificationRequest.parse(["Zalo"])
        XCTAssertTrue(titleOnly?.body == "" && titleOnly?.tag == "")
    }

    // MARK: policy

    func testPreviewToggle() {
        XCTAssertTrue(NotificationPolicy.body("Mẹ: xin chào", showsPreview: true) == "Mẹ: xin chào")
        XCTAssertTrue(NotificationPolicy.body("Mẹ: xin chào", showsPreview: false) == "Bạn có tin nhắn mới")
    }

    func testSuppressesOnlyWhenWatchingThatConversation() {
        func suppress(active: Bool = true, visible: Bool = true, open: String? = "5", tag: String = "5", idle: TimeInterval = 4) -> Bool {
            NotificationPolicy.shouldSuppress(appIsActive: active, mainWindowVisible: visible, openConversation: open, tag: tag, userIdleSeconds: idle)
        }
        XCTAssertTrue(suppress())
        XCTAssertTrue(!suppress(active: false))
        XCTAssertTrue(!suppress(visible: false))
        XCTAssertTrue(!suppress(open: "6"))
        XCTAssertTrue(!suppress(open: nil))
        XCTAssertTrue(!suppress(tag: ""))
        XCTAssertTrue(!suppress(idle: 600))   // user stepped away: official idle rule still notifies
    }

    func testAttachmentTypeSniffing() {
        XCTAssertTrue(NotificationPolicy.attachmentType(for: Data([0x89, 0x50, 0x4E, 0x47, 0x0D]))?.ext == "png")
        XCTAssertTrue(NotificationPolicy.attachmentType(for: Data([0xFF, 0xD8, 0xFF, 0xE0]))?.ext == "jpg")
        XCTAssertTrue(NotificationPolicy.attachmentType(for: Data("GIF89a".utf8))?.ext == "gif")
        XCTAssertTrue(NotificationPolicy.attachmentType(for: Data("RIFF....WEBP".utf8)) == nil)
        XCTAssertTrue(NotificationPolicy.attachmentType(for: Data()) == nil)
    }

    func testSoundURLAllowList() {
        XCTAssertTrue(NotificationPolicy.isSoundURLAllowed(URL(string: "https://stc-chat.zdn.vn/sound/noti.mp3")!))
        XCTAssertTrue(!NotificationPolicy.isSoundURLAllowed(URL(string: "http://stc-chat.zdn.vn/sound/noti.mp3")!))
        XCTAssertTrue(!NotificationPolicy.isSoundURLAllowed(URL(string: "https://evil.example.com/sound/noti.mp3")!))
        XCTAssertTrue(!NotificationPolicy.isSoundURLAllowed(URL(string: "https://stc-chat.zdn.vn/other.mp3")!))
    }
}
