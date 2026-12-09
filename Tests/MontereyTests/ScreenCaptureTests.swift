import AppKit
import XCTest
@testable import Olaz

/// Exercises the process protocol without recording the display or changing the user's clipboard/TCC state.
@MainActor
final class ScreenCaptureTests: XCTestCase {
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=")!

    private func fixture(command: String, text: String? = nil, duplicate: Bool = false, exits: Bool = false) throws -> (URL, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("olaz-capture-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var inner: [String: Any] = ["cmd": command]
        if let text { inner["data"] = text }
        let body = String(decoding: try JSONSerialization.data(withJSONObject: inner), as: UTF8.self)
        let outer = String(decoding: try JSONSerialization.data(withJSONObject: ["id": 7, "data": body]), as: UTF8.self)
        let frame = "@cap_resp@\(outer)@end_cap_resp@"
        let quoted = frame.replacingOccurrences(of: "'", with: "'\\''")
        let executable = folder.appendingPathComponent("helper")
        let script = exits ? "#!/bin/sh\nexit 23\n" : """
        #!/bin/sh
        while IFS= read -r request; do
            printf '%s\\n' "$request" >> "$2/requests"
            case "$request" in
                *zalo:capture*) printf '%s\\n' '\(quoted)\(duplicate ? frame : "")';;
            esac
        done
        """
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return (folder, executable)
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    func testAcceptWritesPNGForOriginalConversationOnlyOnce() async throws {
        let (folder, executable) = try fixture(command: "cap:acceptScrs", duplicate: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = ScreenCapture(executable: executable, logDirectory: folder, verify: { _ in }, hasPermission: { true }, clipboard: { self.png })
        defer { tool.shutdown() }
        var outcomes: [ScreenCapture.Outcome] = []
        tool.onOutcome = { outcomes.append($0) }
        tool.start(in: "u1", withOlaz: true)
        tool.start(in: "u2", withOlaz: true) // busy: cannot retarget the image
        assertMediaCondition(await waitUntil { !tool.isCapturing })
        assertMediaCondition(outcomes.count == 1)
        guard case .send(let url, let id) = try unwrapMedia(outcomes.first) else { return XCTFail("expected send") }
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        assertMediaCondition(id == "u1")
        XCTAssertEqual(try Data(contentsOf: url), png)
        assertMediaCondition(await waitUntil {
            ((try? String(contentsOf: folder.appendingPathComponent("requests"))) ?? "").contains("zalo:recvAck")
        })
    }

    func testCancelDoesNotReadClipboardOrSend() async throws {
        let (folder, executable) = try fixture(command: "cap:cancelScrs", duplicate: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var reads = 0
        let tool = ScreenCapture(executable: executable, logDirectory: folder, verify: { _ in }, hasPermission: { true }, clipboard: { reads += 1; return self.png })
        defer { tool.shutdown() }
        tool.onOutcome = { _ in XCTFail("cancel should not send") }
        tool.start(in: "u1", withOlaz: true)
        assertMediaCondition(await waitUntil { !tool.isCapturing })
        assertMediaCondition(reads == 0)
    }

    func testPermissionDeniedDoesNotLaunchHelper() {
        var requests = 0, verifications = 0, denied = false
        let tool = ScreenCapture(executable: URL(fileURLWithPath: "/bin/cat"), verify: { _ in verifications += 1 }, hasPermission: { false }, requestPermission: { requests += 1 })
        tool.onOutcome = { if case .noPermission = $0 { denied = true } else { XCTFail("expected permission notice") } }
        tool.start(in: "u1", withOlaz: true)
        assertMediaCondition(denied && requests == 1 && verifications == 0 && !tool.isCapturing)
    }

    func testUntrustedHelperCannotStart() {
        let tool = ScreenCapture(executable: URL(fileURLWithPath: "/bin/cat"), verify: { _ in throw CallHelperSignature.Failure(message: "invalid") }, hasPermission: { true })
        var failed = false
        tool.onOutcome = { if case .failed(_, let id) = $0 { failed = id == "u1" } }
        tool.start(in: "u1", withOlaz: true)
        assertMediaCondition(failed && !tool.isCapturing)
    }

    func testCaptureSignatureChecksInstalledHelperAndRejectsOtherCode() throws {
        XCTAssertThrowsError(try CaptureHelperSignature.verify(executable: URL(fileURLWithPath: "/bin/echo")))
        let executable = ScreenCapture.helperExecutable()
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw XCTSkip("Pinned Zalo runtime required") }
        try CaptureHelperSignature.verify(executable: executable)
    }

    func testEmptyClipboardReportsFailure() async throws {
        let (folder, executable) = try fixture(command: "cap:acceptScrs")
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = ScreenCapture(executable: executable, logDirectory: folder, verify: { _ in }, hasPermission: { true }, clipboard: { nil })
        defer { tool.shutdown() }
        var failed = false
        tool.onOutcome = { if case .failed(_, let id) = $0 { failed = id == "u1" } }
        tool.start(in: "u1", withOlaz: true)
        assertMediaCondition(await waitUntil { failed })
        assertMediaCondition(!tool.isCapturing)
    }

    func testHelperExitClearsCaptureAndReportsFailure() async throws {
        let (folder, executable) = try fixture(command: "", exits: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = ScreenCapture(executable: executable, logDirectory: folder, verify: { _ in }, hasPermission: { true })
        defer { tool.shutdown() }
        var failed = false
        tool.onOutcome = { if case .failed(_, let id) = $0 { failed = id == "u1" } }
        tool.start(in: "u1", withOlaz: true)
        assertMediaCondition(await waitUntil { failed })
        assertMediaCondition(!tool.isCapturing)
    }

    func testLogoutCancelsDelayedCaptureAndDropsResult() async throws {
        let (folder, executable) = try fixture(command: "cap:acceptScrs")
        defer { try? FileManager.default.removeItem(at: folder) }
        let engine = ZaloEngine()
        let tool = ScreenCapture(executable: executable, logDirectory: folder, verify: { _ in }, hasPermission: { true }, clipboard: { self.png })
        engine.screenCaptureTool = tool
        tool.onOutcome = { _ in XCTFail("logout must drop the result") }
        tool.start(in: "u1", withOlaz: false)
        assertMediaCondition(tool.isCapturing)
        engine.resetComposer()
        try await Task.sleep(nanoseconds: 500_000_000)
        assertMediaCondition(!tool.isCapturing)
        assertMediaCondition(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("requests").path))
    }
}
