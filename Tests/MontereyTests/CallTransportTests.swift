import XCTest
import Foundation
import Darwin
@testable import Olaz

/// zcall-v2 transport: byte-exact against the Node functions of `main-dist/main.js` (modules "vqv6", "4KIH"),
/// then end to end against a fake native helper speaking the protocol over real UNIX sockets.
final class CallTransportParity: XCTestCase {
    // Produced by Node with main's own `encrypt` (aes-128-cbc, key = base64 secret, zero IV) -> hex.
    static let readyPlain = #"{"type": "update", "command": "native-ready"}"#
    static let readyHex = "aa86e40365c48c1c63fe6b0e0ba67b1e6714eff63021aea7244d4a005c2af764eb549f87c9aa3970730fbe89426fdb22"
    static let makeCallPlain = #"{"type":"request","command":"makeCall","data":{"partner":[{"id":"123","name":"Nguyễn Văn Á 😀"}],"type":1}}"#
    static let makeCallHex = "4d8c2a9b25501aa04cb54e198212e58862cba9a3ebf2b085db3fae014058cc44934645a90f7b159785adfa1838e03fe7a31469c518d7a0b38e3753b51a932e02748a204ea14a71609d4cae6c4b61734608756225655836b743a8c3e7a3c175958342d42bdcfab6a5c055b10163783b98a9c38f30385fc2a0d7c812c19ed1944d"

    func testEncryptMatchesNode() throws {
        assertMediaCondition(try CallTransportCrypto.encrypt(Self.readyPlain) == Self.readyHex)
        assertMediaCondition(try CallTransportCrypto.encrypt(Self.makeCallPlain) == Self.makeCallHex)
    }

    func testDecryptMatchesNode() {
        assertMediaCondition(CallTransportCrypto.decrypt(Self.readyHex) == Self.readyPlain)
        assertMediaCondition(CallTransportCrypto.decrypt(Self.makeCallHex) == Self.makeCallPlain)
        // main's decrypt() throws on bad padding / non-hex; so do we (nil).
        assertMediaCondition(CallTransportCrypto.decrypt("zz") == nil)
        assertMediaCondition(CallTransportCrypto.decrypt(String(Self.readyHex.dropLast(2))) == nil)
        assertMediaCondition(CallTransportCrypto.decrypt("") == nil)
    }

    func testRoundTripLargeUnicode() throws {
        let text = String(repeating: "Xin chào 😀 Zalo — ", count: 500)
        assertMediaCondition(CallTransportCrypto.decrypt(try CallTransportCrypto.encrypt(text)) == text)
    }

    func testKeyIsSixteenBytes() {
        assertMediaCondition(CallTransportCrypto.defaultKey.count == 16)
    }

    func testSingleChunkIsPayloadAndDollar() {
        var chunker = CallChunker()
        assertMediaCondition(chunker.chunks(of: "abcd") == ["abcd$"])
        assertMediaCondition(chunker.chunks(of: String(repeating: "a", count: 4000)) == [String(repeating: "a", count: 4000) + "$"])
        assertMediaCondition(chunker.chunks(of: "") == ["$"])
    }

    func testChunksMatchBuildListMsgs() {
        // Node: build(hex(10112 chars), 77) -> lengths [4009, 4009, 2121], suffixes "#77#3#<i>#$"
        var chunker = CallChunker()
        let payload = String(repeating: "0123456789abcdef", count: 632)   // 10112 chars
        let chunks = chunker.chunks(of: payload, now: Date(timeIntervalSince1970: 0.077))
        assertMediaCondition(chunks.map(\.count) == [4009, 4009, 2121])
        assertMediaCondition(chunks[0].hasSuffix("#77#3#0#$"))
        assertMediaCondition(chunks[1].hasSuffix("#77#3#1#$"))
        assertMediaCondition(chunks[2].hasSuffix("#77#3#2#$"))
        let rebuilt = chunks.map { String($0.dropLast("#77#3#0#$".count)) }.joined()
        assertMediaCondition(rebuilt == payload)
        // Sequence is `max(r + 1, Date.now())`: strictly increasing even within one millisecond.
        let next = chunker.chunks(of: payload, now: Date(timeIntervalSince1970: 0.077))
        assertMediaCondition(next[0].hasSuffix("#78#3#0#$"))
    }

    func testDecoderHandlesSplitAndJoinedFrames() {
        var decoder = CallFrameDecoder()
        var dropped = 0
        let wire = Data((Self.readyHex + "$" + Self.makeCallHex + "$").utf8)
        // Delivered in awkward pieces: mid-frame cuts, then the rest at once.
        var messages = decoder.feed(wire.prefix(40), dropped: &dropped)
        assertMediaCondition(messages.isEmpty)
        messages += decoder.feed(wire.dropFirst(40).prefix(100), dropped: &dropped)
        assertMediaCondition(messages.count == 0 || messages.count == 1)
        messages += decoder.feed(wire.dropFirst(140), dropped: &dropped)
        assertMediaCondition(messages.count == 2)
        assertMediaCondition(messages[0]["command"] as? String == "native-ready")
        assertMediaCondition(messages[1]["command"] as? String == "makeCall")
        assertMediaCondition(dropped == 0)
    }

    func testDecoderWaitsForTheTerminator() {
        var decoder = CallFrameDecoder()
        var dropped = 0
        assertMediaCondition(decoder.feed(Data((Self.readyHex).utf8), dropped: &dropped).isEmpty)
        let messages = decoder.feed(Data("$".utf8), dropped: &dropped)
        assertMediaCondition(messages.count == 1)
        assertMediaCondition(messages.first?["type"] as? String == "update")
        // No plaintext fallback: main's decrypt() throws on it.
        assertMediaCondition(decoder.feed(Data(#"{"type":"update"}$"#.utf8), dropped: &dropped).isEmpty)
        assertMediaCondition(dropped == 1)
    }

    func testDecoderDropsGarbageAndKeepsGoing() {
        var decoder = CallFrameDecoder()
        var dropped = 0
        let messages = decoder.feed(Data(("not-hex$" + Self.readyHex + "$$").utf8), dropped: &dropped)
        assertMediaCondition(messages.count == 1)
        assertMediaCondition(dropped == 1)
    }

    func testDecoderStripsNulBytes() throws {
        // main: JSON.parse(plain.replace(/[\0]/g, ""))
        let hex = try CallTransportCrypto.encrypt("{\"type\":\"update\"\0,\"command\":\"x\"}\0")
        var decoder = CallFrameDecoder()
        var dropped = 0
        let messages = decoder.feed(Data((hex + "$").utf8), dropped: &dropped)
        assertMediaCondition(messages.first?["command"] as? String == "x")
    }

    @MainActor func testIpcArgumentsDecode() {
        let a = CallBridge.decode(["{\"a\":1}", true])
        assertMediaCondition(a?.json == "{\"a\":1}" && a?.optional == true)
        assertMediaCondition(CallBridge.decode(["{\"a\":1}"])?.optional == false)
        // Structured object (table-driven preload member): `_optional` truthy is stripped, falsy stays.
        let b = CallBridge.decode([["type": "update", "_optional": true] as [String: Any]])
        assertMediaCondition(b?.optional == true)
        assertMediaCondition(b?.json.contains("_optional") == false)
        let c = CallBridge.decode([["type": "update", "_optional": false] as [String: Any]])
        assertMediaCondition(c?.optional == false)
        assertMediaCondition(c?.json.contains("_optional") == true)
        assertMediaCondition(CallBridge.decode([]) == nil)
    }

    func testSocketPathLimit() {
        let long = "/tmp/" + String(repeating: "a", count: 120)
        let server = UnixSocketServer(path: long)
        XCTAssertThrowsError(try server.start())
    }
}

// MARK: - Fake native helper

/// Plays `ZaloCall`: connects to both sockets, announces `native-ready`, acknowledges every chunk it reads
/// on the send socket, reassembles chunked messages and records them.
final class FakeNative: @unchecked Sendable {
    private let lock = NSLock()
    private var _received: [String] = []
    private var sendFD: Int32 = -1
    private var recvFD: Int32 = -1
    private var stopped = false
    private let ackEveryChunk: Bool
    /// When set, `run` connects the send socket, then waits for this gate before connecting the recv socket.
    var recvGate: DispatchSemaphore?
    private var holdRecv = false

    init(ackEveryChunk: Bool = true) { self.ackEveryChunk = ackEveryChunk }

    var received: [String] { lock.lock(); defer { lock.unlock() }; return _received }
    var isConnected: Bool { lock.lock(); defer { lock.unlock() }; return sendFD >= 0 && recvFD >= 0 }

    private static func connectUnix(_ path: String) -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in for (i, b) in path.utf8.enumerated() { raw[i] = b } }
        let result = withUnsafePointer(to: &address) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        if result != 0 { close(fd); return -1 }
        return fd
    }

    /// argv[1] = recv path (helper writes to it), argv[2] = send path (helper reads from it).
    func run(recvPath: String, sendPath: String, announceReady: Bool = true) {
        Thread.detachNewThread { [self] in
            let send = Self.connectUnix(sendPath)
            recvGate?.wait()
            let recv = Self.connectUnix(recvPath)
            guard send >= 0, recv >= 0 else { return }
            lock.lock(); sendFD = send; recvFD = recv; lock.unlock()
            if announceReady { sendMessage(CallTransportParity.readyPlain) }
            var pending = Data()
            var parts: [Int: [Int: String]] = [:]
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while true {
                let n = read(send, &buffer, buffer.count)
                if n <= 0 { break }
                pending.append(contentsOf: buffer[0..<n])
                while let end = pending.firstIndex(of: UInt8(ascii: "$")) {
                    let frame = String(decoding: pending[pending.startIndex..<end], as: UTF8.self)
                    pending.removeSubrange(pending.startIndex...end)
                    if ackEveryChunk { var b: UInt8 = 0x06; _ = write(send, &b, 1) }
                    if let hex = reassemble(frame, &parts), let plain = CallTransportCrypto.decrypt(hex) {
                        lock.lock(); _received.append(plain); lock.unlock()
                    }
                }
            }
            lock.lock(); let hold = holdRecv; lock.unlock()
            close(send)
            if !hold { close(recv) }
        }
    }

    /// `payload` or `payload#seq#count#index#`.
    private func reassemble(_ frame: String, _ parts: inout [Int: [Int: String]]) -> String? {
        guard frame.contains("#") else { return frame }
        let fields = frame.split(separator: "#", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 4 || fields.count == 5, let seq = Int(fields[1]), let count = Int(fields[2]),
              let index = Int(fields[3]) else { return nil }
        parts[seq, default: [:]][index] = fields[0]
        guard parts[seq]?.count == count else { return nil }
        let joined = (0..<count).compactMap { parts[seq]?[$0] }.joined()
        parts[seq] = nil
        return joined
    }

    /// helper → main: `hex(AES(json)) + "$"` on the recv socket.
    func sendMessage(_ json: String) {
        guard let hex = try? CallTransportCrypto.encrypt(json) else { return }
        lock.lock(); let fd = recvFD; lock.unlock()
        guard fd >= 0 else { return }
        let bytes = Array((hex + "$").utf8)
        _ = write(fd, bytes, bytes.count)
    }

    func disconnect(keepRecv: Bool = false) {
        lock.lock()
        holdRecv = keepRecv
        let fds = keepRecv ? [sendFD] : [sendFD, recvFD]
        sendFD = -1
        if !keepRecv { recvFD = -1 }
        lock.unlock()
        for fd in fds where fd >= 0 { shutdown(fd, SHUT_RDWR) }
    }

    /// Late EOF of the recv connection (after `disconnect(keepRecv: true)`).
    func closeRecv() {
        lock.lock(); let fd = recvFD; recvFD = -1; lock.unlock()
        if fd >= 0 { shutdown(fd, SHUT_RDWR) }
    }
}

@MainActor
final class FakeProcess: CallProcess {
    var isRunning = true
    var pid: Int32? { isRunning ? 4242 : nil }
    var interrupted = 0, terminated = 0
    let native: FakeNative
    private let onExit: @MainActor (Int32) -> Void
    /// Exit closes only the send socket; the test closes recv later with `native.closeRecv()`.
    var keepRecvOnExit = false
    init(native: FakeNative, onExit: @escaping @MainActor (Int32) -> Void) { self.native = native; self.onExit = onExit }
    func interrupt() { interrupted += 1; exit(2) }
    func terminate() { terminated += 1; exit(15) }
    func forceKill() { exit(9) }
    func exit(_ status: Int32) {
        guard isRunning else { return }
        isRunning = false
        native.disconnect(keepRecv: keepRecvOnExit)
        DispatchQueue.main.async { MainActor.onMainThread { self.onExit(status) } }
    }
}

@MainActor
private final class CallHarness {
    var emitted: [(channel: String, args: [Any])] = []
    var events: [CallBridge.Event] = []
    var processes: [FakeProcess] = []
    var natives: [FakeNative] = []
    var announceReady = true
    var ackEveryChunk = true
    /// Spawn index -> gate holding that helper's recv connection back.
    var recvGates: [Int: DispatchSemaphore] = [:]
    var keepRecvOnExit = false
    var logs: [String] = []
    let base: URL
    let bridge: CallBridge

    var verifyError: Error?
    var reaped = 0

    init(executableExists: Bool = true) {
        // Short path: sockaddr_un holds 103 bytes.
        base = URL(fileURLWithPath: "/tmp/szt-\(UInt32.random(in: 0..<1_000_000))", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        var holder: CallHarness?
        var spawn: CallBridge.Spawn?
        spawn = { recv, send, onExit in
            guard let holder else { throw UnixSocketServer.SocketError(message: "gone") }
            let native = FakeNative(ackEveryChunk: holder.ackEveryChunk)
            native.recvGate = holder.recvGates[holder.natives.count]
            holder.natives.append(native)
            native.run(recvPath: recv, sendPath: send, announceReady: holder.announceReady)
            let process = FakeProcess(native: native, onExit: onExit)
            process.keepRecvOnExit = holder.keepRecvOnExit
            holder.processes.append(process)
            return process
        }
        let exe = executableExists ? URL(fileURLWithPath: "/bin/echo") : URL(fileURLWithPath: "/nonexistent/ZaloCall")
        var emitSink: ((String, [Any]) -> Void)?
        bridge = CallBridge(executable: exe, socketBase: base, spawn: spawn,
                            verify: { _ in if let e = holder?.verifyError { throw e } },
                            reapOrphans: { holder?.reaped += 1 }, emit: { emitSink?($0, $1) }, log: { holder?.logs.append($0) })
        holder = self
        emitSink = { [unowned self] channel, args in emitted.append((channel, args)) }
        bridge.onEvent = { [unowned self] in events.append($0) }
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    func wait(_ what: String, timeout: Double = 5, _ condition: () -> Bool) async -> Bool {
        let end = Date.now.addingTimeInterval(timeout)
        while Date.now < end {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }
}

@MainActor
final class CallBridgeEndToEnd: XCTestCase {
    func testStartsHelperQueuesUntilReadyThenSendsInitFirst() async throws {
        let h = CallHarness()
        h.bridge.setInit(json: #"{"type":"update","command":"init","data":{"local":{"id":"1"}}}"#)
        // `_optional` messages never start the helper; they wait for it.
        h.bridge.sendToNative(json: #"{"type":"control","data":{"act":"x"}}"#, optional: true)
        assertMediaCondition(h.processes.isEmpty)
        // A non-optional message starts it (and goes out after init and the queued control message).
        let big = #"{"type":"request","command":"makeCall","data":{"blob":"\#(String(repeating: "ê", count: 6000))"}}"#
        h.bridge.sendToNative(json: big, optional: false)
        assertMediaCondition(h.processes.count == 1)

        let native = try unwrapMedia(h.natives.first)
        let got = await h.wait("3 messages") { native.received.count >= 3 }
        assertMediaCondition(got)
        let received = native.received
        assertMediaCondition(received.count == 3)
        assertMediaCondition(received[0].contains("\"command\":\"init\""))
        assertMediaCondition(received[1].contains("\"act\":\"x\""))
        assertMediaCondition(received[2] == big)   // multi-chunk message arrives intact
        assertMediaCondition(h.events.contains(.helperStarted(pid: 4242)))
        assertMediaCondition(h.events.contains(.ready))
        // Starting again while running does not spawn a second helper.
        h.bridge.sendToNative(json: #"{"type":"request","command":"endCall","data":null}"#, optional: false)
        assertMediaCondition(h.processes.count == 1)
        _ = await h.wait("endCall") { native.received.count >= 4 }
        assertMediaCondition(native.received.last?.contains("endCall") == true)
        h.bridge.shutdown()
    }

    func testMessagesFlowToTheRenderer() async throws {
        let h = CallHarness()
        h.bridge.sendToNative(json: "{}", optional: false)
        let native = try unwrapMedia(h.natives.first)
        assertMediaCondition(await h.wait("ready") { h.events.contains(.ready) })

        native.sendMessage(#"{"type":"update","command":"callState","data":{"state":"incall"}}"#)
        native.sendMessage(#"{"type":"sendSignal","command":401,"data":{"calleeId":"9","callId":"c"}}"#)
        native.sendMessage(#"{"type":"request","command":"serverTime","data":null}"#)
        native.sendMessage(#"{"type":"request","command":"popup","data":{"header":"H","content":"C"}}"#)
        native.sendMessage(#"{"type":"response","command":"listDevice","data":{"autoAudioInput":true}}"#)
        assertMediaCondition(await h.wait("5 emits") { h.emitted.count >= 5 })
        let channels = h.emitted.map(\.channel)
        assertMediaCondition(channels == ["call-update", "call-send-signal", "call-request", "call-request", "call-response-listDevice"])
        assertMediaCondition(h.emitted[0].args[0] as? String == "callState")
        assertMediaCondition((h.emitted[0].args[1] as? [String: Any])?["state"] as? String == "incall")
        assertMediaCondition(h.emitted[1].args[0] as? Int == 401)   // numeric command kept numeric
        assertMediaCondition(h.events.contains(.callState("incall")))
        assertMediaCondition(h.events.contains(.popup(header: "H", content: "C")))
        h.bridge.shutdown()
    }

    func testNativeExitReportsFreeAndKillMeRestarts() async throws {
        let h = CallHarness()
        h.bridge.setInit(json: #"{"type":"update","command":"init","data":{}}"#)
        h.bridge.sendToNative(json: "{}", optional: false)
        let first = try unwrapMedia(h.natives.first)
        assertMediaCondition(await h.wait("ready") { h.events.contains(.ready) })

        first.sendMessage(#"{"type":"request","command":"killMe","data":null}"#)
        assertMediaCondition(await h.wait("restart") { h.processes.count == 2 })
        assertMediaCondition(h.processes[0].interrupted == 1)
        // The renderer is told the call state is free when the helper goes away.
        let frees = h.emitted.filter { $0.channel == "call-update" && ($0.args.first as? String) == "callState" }
        assertMediaCondition(!frees.isEmpty)
        // The new helper gets the stored init data on its own native-ready.
        let second = try unwrapMedia(h.natives.last)
        assertMediaCondition(await h.wait("second ready") { second.received.contains { $0.contains("\"command\":\"init\"") } })
        h.bridge.shutdown()
    }

    /// Restart ordering seen under load: the new helper's send socket connects *before* the old helper's recv
    /// EOF is delivered (and before the new recv connects). The stale EOF must not reset the new connection.
    func testStaleRecvEndDoesNotResetTheRestartedHelper() async throws {
        let h = CallHarness()
        h.keepRecvOnExit = true
        let gate = DispatchSemaphore(value: 0)
        h.recvGates[1] = gate
        h.bridge.setInit(json: #"{"type":"update","command":"init","data":{}}"#)
        h.bridge.sendToNative(json: "{}", optional: false)
        let first = try unwrapMedia(h.natives.first)
        assertMediaCondition(await h.wait("ready") { h.events.contains(.ready) })

        first.sendMessage(#"{"type":"request","command":"killMe","data":null}"#)
        assertMediaCondition(await h.wait("restart") { h.processes.count == 2 })
        // New helper is on the send socket, its recv is held back; the old recv is still open.
        assertMediaCondition(await h.wait("new send connection") { h.bridge.hasSendConnection })
        let recvEnds = h.logs.filter { $0 == "call: recv end" }.count
        first.closeRecv()
        assertMediaCondition(await h.wait("old recv end") { h.logs.filter { $0 == "call: recv end" }.count > recvEnds })
        assertMediaCondition(h.bridge.hasSendConnection)

        gate.signal()
        let second = try unwrapMedia(h.natives.last)
        assertMediaCondition(await h.wait("second init") { second.received.contains { $0.contains("\"command\":\"init\"") } })
        h.bridge.shutdown()
    }

    func testMissingHelperFailsGracefully() async {
        let h = CallHarness(executableExists: false)
        h.bridge.sendToNative(json: "{}", optional: false)
        h.bridge.sendToNative(json: "{}", optional: false)
        assertMediaCondition(h.processes.isEmpty)
        // Reported once, with a user-readable reason.
        let problems = h.events.compactMap { event -> String? in if case .helperUnavailable(let r) = event { return r } else { return nil } }
        assertMediaCondition(problems.count == 1)
        assertMediaCondition(problems.first?.contains("Zalo") == true)
        assertMediaCondition(!h.bridge.started)
    }

    func testResetKillsHelperAndForgetsQueuedMessages() async throws {
        let h = CallHarness()
        h.announceReady = false      // helper connects but never says native-ready
        h.bridge.sendToNative(json: #"{"n":1}"#, optional: false)
        let native = try unwrapMedia(h.natives.first)
        assertMediaCondition(await h.wait("connected") { native.isConnected })
        h.bridge.reset()
        assertMediaCondition(await h.wait("terminated") { h.processes.first?.terminated == 1 })
        assertMediaCondition(native.received.isEmpty)   // nothing leaked before ready
        h.bridge.shutdown()
    }

    func testSocketsAreRemovedOnShutdown() async throws {
        let h = CallHarness()
        h.bridge.sendToNative(json: "{}", optional: false)
        let recv = h.bridge.recvPath
        assertMediaCondition(FileManager.default.fileExists(atPath: recv))
        let mode = (try FileManager.default.attributesOfItem(atPath: recv)[.posixPermissions] as? NSNumber)?.intValue
        assertMediaCondition(mode == 0o600)
        let directoryMode = (try FileManager.default.attributesOfItem(atPath: (recv as NSString).deletingLastPathComponent)[.posixPermissions] as? NSNumber)?.intValue
        assertMediaCondition(directoryMode == 0o700)
        h.bridge.shutdown()
        assertMediaCondition(!FileManager.default.fileExists(atPath: recv))
    }

    func testStaleDirectoriesOfDeadProcessesAreRemoved() throws {
        let base = URL(fileURLWithPath: "/tmp/szt-stale-\(UInt32.random(in: 0..<1_000_000))", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let dead = base.appendingPathComponent("olaz-call-999999-AbCdEf")
        let mine = base.appendingPathComponent("olaz-call-\(getpid())-AbCdEf")
        let other = base.appendingPathComponent("unrelated")
        for url in [dead, mine, other] { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
        CallBridge.removeStaleDirectories(in: base)
        assertMediaCondition(!fm.fileExists(atPath: dead.path))
        assertMediaCondition(fm.fileExists(atPath: mine.path))
        assertMediaCondition(fm.fileExists(atPath: other.path))
    }
}

// MARK: - Engine state (what the chat header / cards read)

@MainActor
final class CallEngineState: XCTestCase {
    private func conversation(_ id: String, group: Bool = false) -> ZaloEngine.ConversationSummary {
        .init(id: id, isGroup: group, name: "An", avatar: nil, pinned: false, members: 0, unread: 0, preview: nil)
    }

    private func status(_ engine: ZaloEngine, ready: Bool = true, supported: Bool = true, video: Bool = true, busy: Bool = false,
                        conv: (String, Bool)? = ("u1", true), group: [String: Any]? = nil) {
        var call: [String: Any] = ["kind": "status", "ready": ready, "supported": supported, "video": video, "busy": busy]
        if let conv {
            var row: [String: Any] = ["id": conv.0, "can": conv.1]
            if let group { row["group"] = group }
            call["conv"] = row
        }
        engine.handleCall(state: ["page": "main", "call": call])
    }

    func testStubsAreReplacedByRealState() {
        let engine = ZaloEngine()
        engine.call.helperInstalled = true
        assertMediaCondition(!engine.canCall)               // nothing reported yet
        status(engine)
        assertMediaCondition(engine.canCall)
        engine.call.helperProblem = "x"
        assertMediaCondition(!engine.canCall)
    }

    func testHeaderAvailabilityFollowsOfficialRules() {
        let engine = ZaloEngine()
        engine.call.helperInstalled = true
        status(engine)
        assertMediaCondition(engine.callAvailability(for: conversation("u1"), video: false) == .available)
        assertMediaCondition(engine.callAvailability(for: conversation("u1"), video: true) == .available)
        // Groups without a gate from the renderer are not offered.
        assertMediaCondition(engine.callAvailability(for: conversation("g1", group: true), video: true) == .hidden)
        // Official header hides calls for non-friends / OA (`canMakeCallAgain` false).
        status(engine, conv: ("u1", false))
        assertMediaCondition(engine.callAvailability(for: conversation("u1"), video: false) == .hidden)
        // In another call → disabled with a reason.
        status(engine, busy: true)
        if case .disabled = engine.callAvailability(for: conversation("u1"), video: false) {} else { XCTFail("expected disabled") }
        // Video disabled when the account has no video calls.
        status(engine, video: false)
        assertMediaCondition(engine.callAvailability(for: conversation("u1"), video: false) == .available)
        if case .disabled = engine.callAvailability(for: conversation("u1"), video: true) {} else { XCTFail("expected disabled") }
        // Not supported by the account's server config → disabled (buttons stay visible, with a tooltip).
        status(engine, supported: false, conv: ("u1", false))
        if case .disabled = engine.callAvailability(for: conversation("u1"), video: false) {} else { XCTFail("expected disabled") }
    }

    func testMissingHelperDisablesWithReason() {
        let engine = ZaloEngine()
        status(engine)
        engine.call.helperInstalled = false
        guard case .disabled(let reason) = engine.callAvailability(for: conversation("u1"), video: false) else {
            XCTFail("expected disabled"); return
        }
        assertMediaCondition(reason.contains("Zalo"))
    }

    func testGroupHeaderIsVideoOnlyAndFollowsTheRendererGate() {
        let engine = ZaloEngine()
        engine.call.helperInstalled = true
        let group = conversation("g1", group: true)
        // No gate (member count above the remote threshold, calls hidden, status not here yet): no button at all.
        status(engine, conv: ("g1", false))
        assertMediaCondition(engine.callAvailability(for: group, video: true) == .hidden)
        status(engine, conv: ("u1", true), group: ["disabled": false, "feature": true])
        assertMediaCondition(engine.callAvailability(for: group, video: true) == .hidden)          // gate belongs to another conversation
        // Offered: video only (the official header has no group voice button).
        status(engine, conv: ("g1", false), group: ["disabled": false, "feature": true])
        assertMediaCondition(engine.callAvailability(for: group, video: true) == .available)
        assertMediaCondition(engine.callAvailability(for: group, video: false) == .hidden)
        // Remote config -2: shown but off. Server flag `enable_group_call_for_user` off: shown, off, with the reason.
        status(engine, conv: ("g1", false), group: ["disabled": true, "feature": true])
        if case .disabled = engine.callAvailability(for: group, video: true) {} else { XCTFail("expected disabled") }
        status(engine, conv: ("g1", false), group: ["disabled": false, "feature": false])
        guard case .disabled(let reason) = engine.callAvailability(for: group, video: true) else { XCTFail("expected disabled"); return }
        assertMediaCondition(reason.contains("gọi nhóm"))
        // Same device rules as 1-1: busy / no video support.
        status(engine, busy: true, conv: ("g1", false), group: ["disabled": false, "feature": true])
        if case .disabled = engine.callAvailability(for: group, video: true) {} else { XCTFail("expected disabled") }
        status(engine, video: false, conv: ("g1", false), group: ["disabled": false, "feature": true])
        if case .disabled = engine.callAvailability(for: group, video: true) {} else { XCTFail("expected disabled") }
    }

    func testStartCallNeverTouchesTheRendererWhenUnavailable() {
        let engine = ZaloEngine()          // no host: callChat would be a no-op anyway
        engine.startCall(to: "u1", video: false)
        assertMediaCondition(engine.call.notice != nil)     // told why, not silently ignored
        engine.call.notice = nil
        engine.call.helperInstalled = true
        status(engine)
        engine.startCall(to: "g123", video: false)   // the official group header has video only
        assertMediaCondition(engine.call.notice?.title == "Chỉ gọi video cho nhóm")
        engine.call.notice = nil
        engine.startCall(to: "g123", video: true)    // goes to the renderer (no host here), no notice
        assertMediaCondition(engine.call.notice == nil)
    }

    func testIncomingGroupCallBannerShowsGroupName() {
        let engine = ZaloEngine()
        engine.call.helperInstalled = true
        engine.handleCall(state: ["call": ["kind": "incoming", "name": "Gia đình", "caller": "Mẹ", "avatar": "", "group": true, "busy": false]])
        assertMediaCondition(engine.call.incoming?.name == "Gia đình")
        assertMediaCondition(engine.call.incoming?.caller == "Mẹ")
        assertMediaCondition(engine.call.incoming?.group == true)
        // Group name unknown: the caller stands in (no separate caller line), else a generic title.
        engine.handleCall(state: ["call": ["kind": "incoming", "name": "", "caller": "Mẹ", "avatar": "", "group": true, "busy": false]])
        assertMediaCondition(engine.call.incoming?.name == "Mẹ")
        assertMediaCondition(engine.call.incoming?.caller == nil)
        engine.handleCall(state: ["call": ["kind": "incoming", "name": "", "caller": "", "avatar": "", "group": true, "busy": false]])
        assertMediaCondition(engine.call.incoming?.name == "Cuộc gọi nhóm")
        // Busy: nothing rings.
        engine.call.incoming = nil
        engine.handleCall(state: ["call": ["kind": "incoming", "name": "Gia đình", "avatar": "", "group": true, "busy": true]])
        assertMediaCondition(engine.call.incoming == nil)
    }

    func testPickerRequestsOpenAndCloseTheSheet() {
        let engine = ZaloEngine()
        let request: [String: Any] = [
            "kind": "picker", "token": "t1", "add": false, "video": true,
            "group": ["id": "g1", "name": "Gia đình", "avatar": ""],
            "max": 4, "existing": [], "note": "",
            "members": [["id": "u2", "name": "Mẹ", "avatar": ""], ["id": "u3", "name": "", "avatar": "https://x.test/a.jpg"], ["id": "", "name": "bỏ"]],
        ]
        engine.handleCall(state: ["call": request])
        let picker = engine.call.picker
        assertMediaCondition(picker?.id == "t1" && picker?.adding == false && picker?.video == true)
        assertMediaCondition(picker?.groupName == "Gia đình" && picker?.maxSelectable == 4)
        assertMediaCondition(picker?.members.map(\.id) == ["u2", "u3"])            // rows without an id are dropped
        assertMediaCondition(picker?.members[1].name == "Người dùng Zalo")           // never an empty row
        assertMediaCondition(picker?.members[1].avatar != nil)
        // A malformed request (no token) is ignored; closing another token leaves the open one alone.
        engine.handleCall(state: ["call": ["kind": "picker", "members": []]])
        engine.handleCall(state: ["call": ["kind": "pickerClosed", "token": "other"]])
        assertMediaCondition(engine.call.picker?.id == "t1")
        engine.handleCall(state: ["call": ["kind": "pickerClosed", "token": "t1"]])    // the call ended / modal closed
        assertMediaCondition(engine.call.picker == nil)
        // Add-participant: the running call's video state is unknown (null) — no icon is implied.
        engine.handleCall(state: ["call": ["kind": "picker", "token": "t2", "add": true, "video": NSNull(), "group": [:], "max": 4, "members": []]])
        assertMediaCondition(engine.call.picker?.adding == true && engine.call.picker?.video == nil)
    }

    func testPickerSelectionFollowsTheOfficialModal() {
        let members = ["a", "b", "c", "d", "e"].map { GroupCallPicker.Member(id: $0, name: "Bạn \($0)", avatar: nil) }
        let picker = GroupCallPicker(id: "t", adding: true, video: true, groupName: "G", maxSelectable: 2, existing: ["e"], members: members)
        var selection: [String] = []
        selection = picker.toggled("a", in: selection).selection
        selection = picker.toggled("b", in: selection).selection
        assertMediaCondition(selection == ["a", "b"])
        // Beyond max_mem the item is refused and the toast shows; removing is always possible.
        let over = picker.toggled("c", in: selection)
        assertMediaCondition(over.selection == ["a", "b"] && over.overLimit)
        assertMediaCondition(picker.limitMessage == "Bạn chỉ có thể mời 2 người khác")
        selection = picker.toggled("a", in: selection).selection
        assertMediaCondition(selection == ["b"])
        // Already in the call (ticked, disabled) and unknown ids never change the selection.
        assertMediaCondition(picker.toggled("e", in: selection).selection == ["b"])
        assertMediaCondition(picker.toggled("zzz", in: selection).selection == ["b"])
        assertMediaCondition(picker.title == "Thêm người vào cuộc gọi" && picker.confirmTitle == "Thêm")
    }

    func testPickerSearchFoldsVietnamese() {
        let members = [("1", "Nguyễn Đức Anh"), ("2", "Lê Thị Hằng"), ("3", "Trần Văn Bình")]
            .map { GroupCallPicker.Member(id: $0.0, name: $0.1, avatar: nil) }
        let picker = GroupCallPicker(id: "t", adding: false, video: true, groupName: "G", maxSelectable: 4, members: members)
        assertMediaCondition(picker.members(matching: "duc").map(\.id) == ["1"])
        assertMediaCondition(picker.members(matching: "  HANG ").map(\.id) == ["2"])
        assertMediaCondition(picker.members(matching: "").count == 3)
        assertMediaCondition(picker.members(matching: "xyz").isEmpty)
    }

    func testConfirmWithoutRendererStillClosesPicker() {
        let engine = ZaloEngine()
        let picker = GroupCallPicker(id: "t", adding: false, video: true, groupName: "G", maxSelectable: 2,
                                     members: [.init(id: "a", name: "A", avatar: nil)])
        engine.call.picker = picker
        engine.confirmGroupPicker(picker, selected: ["a"])
        assertMediaCondition(engine.call.picker == nil)
        engine.call.picker = picker
        engine.cancelGroupPicker(GroupCallPicker(id: "other", adding: false, video: true, groupName: "G", maxSelectable: 1, members: []))
        assertMediaCondition(engine.call.picker?.id == "t")             // another token does nothing
        engine.cancelGroupPicker(picker)
        assertMediaCondition(engine.call.picker == nil)
    }

    func testIncomingCallBannerAndBusyCall() {
        let engine = ZaloEngine()
        engine.call.helperInstalled = true          // independent of whether this Mac has the Zalo runtime
        engine.handleCall(state: ["call": ["kind": "incoming", "name": "Mẹ", "avatar": "", "group": false, "busy": true]])
        assertMediaCondition(engine.call.incoming == nil)       // already in a call: the client auto-declines, nothing rings
        engine.handleCall(state: ["call": ["kind": "incoming", "name": "Mẹ", "avatar": "", "group": false, "busy": false]])
        assertMediaCondition(engine.call.incoming?.name == "Mẹ")
        engine.handleCall(event: .callState("free"))
        assertMediaCondition(engine.call.incoming == nil)
    }

    func testNativePopupSurfacesAsNotice() {
        let engine = ZaloEngine()
        engine.handleCall(event: .popup(header: "Lỗi", content: "Không tìm thấy micro"))
        assertMediaCondition(engine.call.notice?.message == "Không tìm thấy micro")
        engine.handleCall(event: .helperUnavailable("thiếu"))
        assertMediaCondition(engine.call.helperProblem == "thiếu")
        engine.handleCall(event: .helperStarted(pid: 77))
        assertMediaCondition(engine.call.helperProblem == nil && engine.call.nativeRunning && engine.call.nativePID == 77)
    }

    func testResultMessages() {
        assertMediaCondition(ZaloEngine.callFailureMessage("started") == nil)
        assertMediaCondition(ZaloEngine.callFailureMessage("busy") != nil)
        assertMediaCondition(ZaloEngine.callFailureMessage("whatever") != nil)
    }
}

// MARK: - Safety: signature, orphans, directories, flow control

@MainActor
final class CallBridgeSafety: XCTestCase {
    func testUnsignedHelperIsNeverSpawned() {
        let h = CallHarness()
        h.verifyError = CallHelperSignature.Failure(message: "chữ ký sai")
        h.bridge.sendToNative(json: "{}", optional: false)
        assertMediaCondition(h.processes.isEmpty && !h.bridge.started)
        assertMediaCondition(h.events.contains(.helperUnavailable("chữ ký sai")))
        // Checked again before every spawn: fixed signature -> starts.
        h.verifyError = nil
        h.bridge.sendToNative(json: "{}", optional: false)
        assertMediaCondition(h.processes.count == 1)
        h.bridge.shutdown()
    }

    func testOrphansAreReapedOncePerRun() {
        let h = CallHarness()
        h.bridge.sendToNative(json: "{}", optional: false)
        h.bridge.reset()
        h.bridge.sendToNative(json: "{}", optional: false)
        assertMediaCondition(h.reaped == 1)
        h.bridge.shutdown()
    }

    func testRealSignatureCheck() throws {
        // Anything that is not Zalo's helper fails the requirement.
        XCTAssertThrowsError(try CallHelperSignature.verify(executable: URL(fileURLWithPath: "/bin/echo")))
        // The installed helper (when Zalo.app is present) passes.
        let exe = CallBridge.helperExecutable()
        if CallBridge.isHelperInstalled() { try CallHelperSignature.verify(executable: exe) }
    }

    func testOrphanMatchingOnlyTouchesOurStaleDirectories() {
        let dead = "/tmp/olaz-call-999999-AbCdEf"
        assertMediaCondition(CallOrphans.staleOwner(argv: ["ZaloCall", dead + "/recv", dead + "/send"]) == 999999)
        assertMediaCondition(CallOrphans.staleOwner(argv: ["ZaloCall", "/tmp/szc-999999-Zz9Zz9/recv", "/tmp/szc-999999-Zz9Zz9/send"]) == 999999)
        // Alive owner (this process), the official Zalo's fixed sockets, odd shapes: untouched.
        let mine = "/tmp/olaz-call-\(getpid())-AbCdEf"
        assertMediaCondition(CallOrphans.staleOwner(argv: ["ZaloCall", mine + "/recv", mine + "/send"]) == nil)
        assertMediaCondition(CallOrphans.staleOwner(argv: ["ZaloCall", "/tmp/socketzalorecv2021", "/tmp/socketzalosend2021"]) == nil)
        assertMediaCondition(CallOrphans.staleOwner(argv: ["ZaloCall", dead + "/recv", "/elsewhere/send"]) == nil)
        assertMediaCondition(CallOrphans.staleOwner(argv: ["ZaloCall"]) == nil)
    }

    func testProcArgsParsing() {
        var data = Data()
        var argc: Int32 = 3
        withUnsafeBytes(of: &argc) { data.append(contentsOf: $0) }
        data.append(contentsOf: Array("/x/ZaloCall".utf8) + [0, 0, 0])
        for arg in ["ZaloCall", "/a/recv", "/a/send"] { data.append(contentsOf: Array(arg.utf8) + [0]) }
        data.append(contentsOf: Array("ENV=1".utf8) + [0])
        assertMediaCondition(CallOrphans.parseProcArgs(data) == ["ZaloCall", "/a/recv", "/a/send"])
        assertMediaCondition(CallOrphans.parseProcArgs(Data([1, 2])) == nil)
        // Our own argv is readable (same user).
        assertMediaCondition(CallOrphans.arguments(of: getpid())?.isEmpty == false)
    }

    func testSocketDirectoryIsFreshAndPrivate() throws {
        let h = CallHarness()
        // A hostile pre-existing directory with a predictable name is not reused.
        let predictable = "/tmp/szc-\(getpid())"
        try? FileManager.default.createDirectory(atPath: predictable, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o777])
        defer { try? FileManager.default.removeItem(atPath: predictable) }
        h.bridge.sendToNative(json: "{}", optional: false)
        let directory = (h.bridge.recvPath as NSString).deletingLastPathComponent
        assertMediaCondition(directory != predictable)
        let attrs = try FileManager.default.attributesOfItem(atPath: directory)
        assertMediaCondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        assertMediaCondition((attrs[.ownerAccountID] as? NSNumber)?.uint32Value == getuid())
        h.bridge.shutdown()
    }

    func testStalledHelperNeverGetsASecondChunkInFlight() async throws {
        let h = CallHarness()
        h.ackEveryChunk = false     // never acknowledges
        h.bridge.sendToNative(json: "{}", optional: false)
        let native = try unwrapMedia(h.natives.first)
        assertMediaCondition(await h.wait("ready") { h.events.contains(.ready) })
        let big = #"{"blob":"\#(String(repeating: "a", count: 9000))"}"#
        h.bridge.sendToNative(json: big, optional: false)
        try await Task.sleep(nanoseconds: 600_000_000)
        // Only the first chunk ("{}") is on the wire; without an ack nothing else is written, however long it takes.
        assertMediaCondition(native.received == ["{}"])
        h.bridge.shutdown()
    }

    func testAfterConnectMessagesGoImmediately() async throws {
        let h = CallHarness()
        h.announceReady = false     // connected, but never says native-ready
        h.bridge.sendToNative(json: #"{"n":1}"#, optional: false)
        let native = try unwrapMedia(h.natives.first)
        assertMediaCondition(await h.wait("connected") { native.isConnected })
        _ = await h.wait("send registered") { h.bridge.nativeReady == false && native.isConnected }
        try await Task.sleep(nanoseconds: 100_000_000)
        h.bridge.sendToNative(json: #"{"n":2}"#, optional: false)
        // Official: once the send socket is connected, messages are written at once (only earlier ones wait).
        assertMediaCondition(await h.wait("n2") { native.received.contains(#"{"n":2}"#) })
        assertMediaCondition(!native.received.contains(#"{"n":1}"#))   // queued before the connection: waits for native-ready
        h.bridge.shutdown()
    }

    func testResetAllowsAFreshStartRightAway() async throws {
        let h = CallHarness()
        h.bridge.sendToNative(json: "{}", optional: false)
        assertMediaCondition(await h.wait("ready") { h.events.contains(.ready) })
        h.bridge.reset()
        assertMediaCondition(!h.bridge.started)
        h.bridge.sendToNative(json: "{}", optional: false)
        assertMediaCondition(h.processes.count == 2)
        h.bridge.shutdown()
    }
}

@MainActor
final class CallCleanupTests: XCTestCase {
    private func activeEngine() -> ZaloEngine {
        let engine = ZaloEngine()
        engine.call.busy = true
        engine.call.nativeRunning = true
        engine.call.nativePID = 42
        engine.call.nativeState = "incall"
        engine.call.incoming = CallState.Incoming(name: "An", group: false)
        engine.call.picker = GroupCallPicker(id: "p", adding: true, video: true, groupName: "Nhóm", maxSelectable: 2, members: [])
        return engine
    }

    func testHelperFailureClosesIncomingAndPicker() {
        let engine = activeEngine()
        engine.handleCall(event: .helperUnavailable("invalid"))
        assertMediaCondition(!engine.call.busy && !engine.call.nativeRunning && engine.call.nativePID == nil)
        assertMediaCondition(engine.call.incoming == nil && engine.call.picker == nil && engine.call.nativeState == nil)
        assertMediaCondition(engine.call.helperProblem == "invalid")
    }

    func testHelperCrashAllowsRetryAndExplainsExit() {
        let engine = activeEngine()
        engine.handleCall(event: .exited(9))
        assertMediaCondition(!engine.call.busy && !engine.call.nativeRunning && engine.call.nativePID == nil)
        assertMediaCondition(engine.call.incoming == nil && engine.call.picker == nil && engine.call.nativeState == nil)
        assertMediaCondition(engine.call.notice != nil && engine.call.helperProblem == nil)
    }

    func testPlannedHelperRestartDoesNotRaiseFailureNotice() {
        let engine = activeEngine()
        engine.handleCall(event: .exited(SIGINT))
        assertMediaCondition(!engine.call.nativeRunning && engine.call.incoming == nil && engine.call.picker == nil)
        assertMediaCondition(engine.call.notice == nil)
    }

    func testHangupDropsPickerAndIncoming() {
        let engine = activeEngine()
        engine.handleCall(event: .callState("free"))
        assertMediaCondition(engine.call.incoming == nil && engine.call.picker == nil)
    }

    func testLogoutForgetsPreviousCallAccountState() {
        let engine = activeEngine()
        engine.call.supported = true
        engine.call.rendererReady = true
        engine.resetCalls()
        assertMediaCondition(!engine.canCall && !engine.call.busy && !engine.call.nativeRunning)
        assertMediaCondition(engine.call.incoming == nil && engine.call.picker == nil && engine.call.nativePID == nil)
    }
}

@MainActor
final class SignedCallHelperTests: XCTestCase {
    /// No account init or call request is supplied: this checks startup and the real encrypted socket handshake only.
    func testPinnedHelperReachesNativeReadyThroughBridge() async throws {
        guard CallBridge.isHelperInstalled() else { throw XCTSkip("Pinned Zalo runtime required") }
        var events: [CallBridge.Event] = []
        let bridge = CallBridge(reapOrphans: {}, emit: { _, _ in })
        bridge.onEvent = { events.append($0) }
        defer { bridge.shutdown() }
        bridge.startNative()
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, !events.contains(.ready) {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        assertMediaCondition(events.contains(.ready), "Signed helper did not complete native-ready on Monterey: \(events)")
        assertMediaCondition(bridge.nativeReady && bridge.helperPID != nil)
    }
}
