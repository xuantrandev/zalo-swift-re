import XCTest
import Foundation
@testable import Olaz

/// The ZaloCap stdout framing (main.js "F58p"), composer outcome decoding and the reminder sheet's time chips.
@MainActor
final class ComposerTests: XCTestCase {
    func testFramesAreCutOutOfLogNoise() {
        var buffer = "\" 2026/10/27 - 08:15:09:198 | MainWindow::connectEvents\"\nSUCCESS_INIT\n"
            + #"@cap_resp@{"id":7,"data":"{\"cmd\":\"cap:recvReq\",\"data\":\"zalo:capture\"}"}@end_cap_resp@"#
            + "log line\n"
            + #"@cap_resp@{"id":8,"data":"{\"cmd\":\"cap:forwardScrs\",\"data\":\"/tmp/shot.png\"}"}@end_"#
        let first = ScreenCapture.frames(in: &buffer)
        assertMediaCondition(first.count == 1)
        assertMediaCondition(first.first?.command == "cap:recvReq")
        assertMediaCondition(first.first?.data as? String == "zalo:capture")
        assertMediaCondition((first.first?.id as? NSNumber)?.intValue == 7)
        // The second frame is incomplete: kept until its end marker arrives.
        assertMediaCondition(buffer.hasPrefix("@cap_resp@"))
        buffer += "cap_resp@"
        let second = ScreenCapture.frames(in: &buffer)
        assertMediaCondition(second.map(\.command) == ["cap:forwardScrs"])
        assertMediaCondition(second.first?.data as? String == "/tmp/shot.png")
        assertMediaCondition(buffer.isEmpty)
    }

    func testFrameSplitAcrossChunksAndLineBreaks() {
        var buffer = "noise @cap_"
        assertMediaCondition(ScreenCapture.frames(in: &buffer).isEmpty)
        buffer += "resp@{\"id\":1,\r\n\"data\":\"{\\\"cmd\\\":\\\"cap:acceptScrs\\\"}\"}@end_cap_resp@"
        let frames = ScreenCapture.frames(in: &buffer)
        assertMediaCondition(frames.map(\.command) == ["cap:acceptScrs"])
        assertMediaCondition(frames.first?.data == nil)
    }

    func testGarbageWithoutFrameStaysBounded() {
        var buffer = String(repeating: "x", count: 5000)
        assertMediaCondition(ScreenCapture.frames(in: &buffer).isEmpty)
        assertMediaCondition(buffer.count <= "@cap_resp@".count)
    }

    func testOutcomes() {
        assertMediaCondition(ComposerOutcome(json: ["status": "done"]) == .done)
        assertMediaCondition(ComposerOutcome(json: ["status": "cancelled"]) == .cancelled)
        // The official toast already said why (too many files).
        assertMediaCondition(ComposerOutcome(json: ["status": "invalid"]) == .cancelled)
        assertMediaCondition(ComposerOutcome(json: ["status": "invalid", "text": "Vui lòng nhập nội dung nhắc hẹn"]) == .failed("Vui lòng nhập nội dung nhắc hẹn"))
        assertMediaCondition(ComposerOutcome(json: ["status": "locked", "text": "x"]) == .failed("x"))
        if case .pending = ComposerOutcome(json: ["status": "pending"]) {} else { XCTFail("pending") }
        assertMediaCondition(ComposerOutcome(json: nil) == .failed(ComposerOutcome.genericFailure))
    }

    func testReminderTitleLimits() throws {
        let info = try unwrapMedia(ReminderComposeInfo(json: ["allowed": true, "titleMaxChars": 10, "titleMaxBytes": 12]))
        assertMediaCondition(!info.titleTooLong("abc"))
        assertMediaCondition(info.titleTooLong(String(repeating: "a", count: 10)))
        // 5 characters, 15 UTF-8 bytes.
        assertMediaCondition(info.titleTooLong("ệệệệệ"))
    }

    func testReminderChips() throws {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let now = try unwrapMedia(calendar.date(from: DateComponents(year: 2026, month: 10, day: 27, hour: 22, minute: 50, second: 41)))
        let in30 = ReminderComposeSheet.time(for: .in30, from: now)
        assertMediaCondition(calendar.component(.second, from: in30) == 0)
        assertMediaCondition(calendar.component(.hour, from: in30) == 23 && calendar.component(.minute, from: in30) == 20)
        let tomorrow = ReminderComposeSheet.time(for: .tomorrow9, from: now)
        assertMediaCondition(calendar.component(.day, from: tomorrow) == 28 && calendar.component(.hour, from: tomorrow) == 9 && calendar.component(.minute, from: tomorrow) == 0)
    }
}
