import XCTest
import Foundation
import AppKit
import Network
@testable import Olaz

final class HTTPParserTests: XCTestCase {
    private func parse(_ text: String, eof: Bool = false, maxBody: Int = 1 << 20) throws -> HTTPResponseParser.Response? {
        var parser = HTTPResponseParser(maxBody: maxBody)
        if try parser.feed(Data(text.utf8)) { return parser.response }
        return eof ? try parser.finish() : nil
    }

    func testContentLength() throws {
        let r = try parse("HTTP/1.1 200 OK\r\nContent-Length: 5\r\nContent-Type: image/png\r\n\r\nhello")
        XCTAssertTrue(r?.status == 200)
        XCTAssertTrue(r?.headers["content-type"] == "image/png")
        XCTAssertTrue(r?.body == Data("hello".utf8))
        XCTAssertTrue(r?.framed == true)
        XCTAssertTrue(try parse("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhel") == nil)
        do {
            _ = try {
            try parse("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhel", eof: true)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.closedEarly) }
    }

    func testChunked() throws {
        let text = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6;ext=1\r\n world\r\n0\r\n\r\n"
        let r = try parse(text)
        XCTAssertTrue(r?.body == Data("hello world".utf8))
        XCTAssertTrue(r?.framed == true)
        XCTAssertTrue(try parse("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhel") == nil)
    }

    func testIncrementalByteByByteMatchesWhole() throws {
        let text = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\nA\r\n0123456789\r\n0\r\nX-T: 1\r\n\r\n"
        var parser = HTTPResponseParser()
        var done = false
        for byte in Data(text.utf8) { done = try parser.feed(Data([byte])) }
        XCTAssertTrue(done)
        XCTAssertTrue(parser.response?.body == Data("abc0123456789".utf8))
    }

    func testReadUntilCloseIsNotFramed() throws {
        let text = "HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nabc"
        XCTAssertTrue(try parse(text) == nil)
        let r = try parse(text, eof: true)
        XCTAssertTrue(r?.body == Data("abc".utf8))
        XCTAssertTrue(r?.framed == false)
    }

    func testRedirectHeaders() throws {
        let r = try parse("HTTP/1.1 302 Found\r\nLocation: https://x.example/a\r\nContent-Length: 0\r\n\r\n")
        XCTAssertTrue(r?.status == 302)
        XCTAssertTrue(r?.headers["location"] == "https://x.example/a")
    }

    func testGarbageThrows() {
        do {
            _ = try { try parse("nope\r\n\r\n", eof: true) }()
            XCTFail("Expected an error")
        } catch { XCTAssertTrue(error is HTTPResponseParser.ParseError) }
    }

    func testRejectsNegativeAndSignedSizes() {
        for size in ["-1", "-5", "+5", "0x5", "5 5", ""] {
            do {
            _ = try {
                try parse("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n\(size)\r\nhello\r\n0\r\n\r\n")
            }()
            XCTFail("chunk \(size)")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.malformed) }
        }
        for length in ["-1", "+5", "abc", "5, 6", "1e3"] {
            do {
            _ = try {
                try parse("HTTP/1.1 200 OK\r\nContent-Length: \(length)\r\n\r\nhello")
            }()
            XCTFail("length \(length)")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.malformed) }
        }
    }

    func testRejectsHugeSizes() {
        do {
            _ = try {      // would overflow Int
            try parse("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nFFFFFFFFFFFFFFFFFF\r\nx")
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.malformed) }
        do {
            _ = try {
            try parse("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nFFFFFFFFFFFFFF\r\nx")
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.tooLarge) }
        do {
            _ = try {
            try parse("HTTP/1.1 200 OK\r\nContent-Length: 99999999999999999999\r\n\r\n")
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.malformed) }
        do {
            _ = try {
            try parse("HTTP/1.1 200 OK\r\nContent-Length: 2000000\r\n\r\n")
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.tooLarge) }
    }

    func testCapsAccumulatedChunks() {
        do {
            _ = try {
            try parse("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n6\r\nabcdef\r\n6\r\nabcdef\r\n0\r\n\r\n", maxBody: 10)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.tooLarge) }
        do {
            _ = try {
            try parse("HTTP/1.1 200 OK\r\n\r\nabcdefghijkl", maxBody: 10)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.tooLarge) }
    }
}

/// Streaming mode: the body goes to a file handle instead of memory, with the same framing validation.
final class HTTPStreamingParserTests: XCTestCase {
    private let temp = FileManager.default.temporaryDirectory.appendingPathComponent("sz-stream-\(UUID().uuidString).part")

    /// Feeds `pieces` into a sink-backed parser. Returns the response (nil if incomplete) and the file bytes.
    private func stream(_ pieces: [Data], eof: Bool = false, maxBody: Int = 1 << 20) throws -> (HTTPResponseParser.Response?, Data) {
        XCTAssertTrue(FileManager.default.createFile(atPath: temp.path, contents: nil))
        let handle = try FileHandle(forWritingTo: temp)
        var parser = HTTPResponseParser(maxBody: maxBody, sink: handle)
        var response: HTTPResponseParser.Response?
        do {
            for piece in pieces where try parser.feed(piece) { response = parser.response; break }
            if response == nil, eof { response = try parser.finish() }
        } catch {
            try? handle.close()
            throw error
        }
        try handle.close()
        return (response, try Data(contentsOf: temp))
    }

    private func cleanup() { try? FileManager.default.removeItem(at: temp) }

    private func bytes(_ text: String) -> Data { Data(text.utf8) }

    func testContentLengthIntoFile() throws {
        defer { cleanup() }
        let payload = Data((0..<200_000).map { UInt8($0 % 251) })
        var pieces = [bytes("HTTP/1.1 200 OK\r\nContent-Length: \(payload.count)\r\n\r\n")]
        var offset = 0
        while offset < payload.count {            // uneven pieces
            let end = min(payload.count, offset + 7_919)
            pieces.append(payload[offset..<end]); offset = end
        }
        let (response, file) = try stream(pieces)
        XCTAssertTrue(response?.status == 200)
        XCTAssertTrue(response?.framed == true)
        XCTAssertTrue(response?.body.isEmpty == true)
        XCTAssertTrue(response?.bodyLength == payload.count)
        XCTAssertTrue(file == payload)
    }

    func testChunkedIntoFile() throws {
        defer { cleanup() }
        let text = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6;ext=1\r\n world\r\n0\r\nX-T: 1\r\n\r\n"
        let (response, file) = try stream(Array(bytes(text)).map { Data([$0]) })    // byte by byte
        XCTAssertTrue(response?.framed == true)
        XCTAssertTrue(response?.bodyLength == 11)
        XCTAssertTrue(file == bytes("hello world"))
    }

    func testTruncatedContentLengthThrowsAndIsNotFramed() throws {
        defer { cleanup() }
        do {
            _ = try {
            try stream([bytes("HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nhel")], eof: true)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.closedEarly) }
    }

    func testTruncatedChunkedThrows() throws {
        defer { cleanup() }
        do {
            _ = try {
            try stream([bytes("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n5\r\nwor")], eof: true)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.closedEarly) }
        do {
            _ = try {       // missing terminating chunk
            try stream([bytes("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n")], eof: true)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.closedEarly) }
    }

    func testBodyOfNon2xxIsDiscarded() throws {
        defer { cleanup() }
        let (redirect, redirectFile) = try stream([bytes("HTTP/1.1 302 Found\r\nLocation: https://x.example/a\r\nContent-Length: 5\r\n\r\nmoved")])
        XCTAssertTrue(redirect?.status == 302)
        XCTAssertTrue(redirect?.headers["location"] == "https://x.example/a")
        XCTAssertTrue(redirect?.bodyLength == 5)
        XCTAssertTrue(redirectFile.isEmpty)
    }

    func testLimitsApplyWhileStreaming() throws {
        defer { cleanup() }
        do {
            _ = try {
            try stream([bytes("HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\n")], maxBody: 10)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.tooLarge) }
        do {
            _ = try {
            try stream([bytes("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n6\r\nabcdef\r\n6\r\nabcdef\r\n0\r\n\r\n")], maxBody: 10)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.tooLarge) }
        do {
            _ = try {
            try stream([bytes("HTTP/1.1 200 OK\r\n\r\nabcdefghijkl")], maxBody: 10)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertEqual(error as? HTTPResponseParser.ParseError, HTTPResponseParser.ParseError.tooLarge) }
    }

    func testMemoryModeReportsBodyLength() throws {
        var parser = HTTPResponseParser()
        XCTAssertTrue(try parser.feed(bytes("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello")))
        XCTAssertTrue(parser.response?.bodyLength == 5)
        XCTAssertTrue(parser.expectedLength == 5)
    }

    func testDownloadFailureLeavesNoFile() async throws {
        // Unsupported URL scheme fails before any I/O; the destination must not exist afterwards.
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("sz-\(UUID().uuidString).part")
        do {
            _ = try await {
            try await PinnedHTTPSClient.download(URL(string: "http://example.com/x")!, addresses: [], to: target)
        }()
            XCTFail("Expected an error")
        } catch {  }
        XCTAssertTrue(!FileManager.default.fileExists(atPath: target.path))
        // No usable address: the (empty) destination is cleaned up too.
        do {
            _ = try await {
            try await PinnedHTTPSClient.download(URL(string: "https://example.com/x")!, addresses: [], to: target)
        }()
            XCTFail("Expected an error")
        } catch {  }
        XCTAssertTrue(!FileManager.default.fileExists(atPath: target.path))
    }
}

final class FilesCacheTests: XCTestCase {
    private func tempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sz-files-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Writes `size` bytes and sets both access and modification time to `age` seconds ago.
    @discardableResult
    private func make(_ name: String, in dir: URL, size: Int, age: TimeInterval) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(count: size).write(to: url)
        let t = time_t(Date().timeIntervalSince1970 - age)
        var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
        XCTAssertTrue(utimes(url.path, &times) == 0)
        return url
    }

    func testRemovesStalePartsKeepsFreshOnes() throws {
        let dir = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let stale = try make(".a.part", in: dir, size: 10, age: 3600)
        let fresh = try make(".b.part", in: dir, size: 10, age: 5)
        let done = try make("c.pdf", in: dir, size: 10, age: 3600)
        MediaLoader.trimFiles(in: dir, limit: 1_000_000)
        XCTAssertTrue(!FileManager.default.fileExists(atPath: stale.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: done.path))
    }

    func testEvictsLeastRecentlyUsedFirstAndSparesKept() throws {
        let dir = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let oldest = try make("old.bin", in: dir, size: 100, age: 3000)
        let middle = try make("mid.bin", in: dir, size: 100, age: 2000)
        let newest = try make("new.bin", in: dir, size: 100, age: 1000)
        let part = try make(".x.part", in: dir, size: 100, age: 1)       // not counted, never evicted by size
        MediaLoader.trimFiles(in: dir, limit: 250, keeping: oldest)       // 300 > 250: oldest is kept, so mid goes
        XCTAssertTrue(FileManager.default.fileExists(atPath: oldest.path))
        XCTAssertTrue(!FileManager.default.fileExists(atPath: middle.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newest.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: part.path))
        MediaLoader.trimFiles(in: dir, limit: 150)                        // 200 > 150: now oldest is evicted
        XCTAssertTrue(!FileManager.default.fileExists(atPath: oldest.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newest.path))
    }

    func testQuarantineIsApplied() throws {
        let dir = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = try make("q.bin", in: dir, size: 4, age: 0)
        MediaLoader.applyQuarantine(to: file, origin: URL(string: "https://res-zalo.zadn.vn/x.bin")!)
        let values = try file.resourceValues(forKeys: [.quarantinePropertiesKey])
        XCTAssertTrue(values.quarantineProperties?["LSQuarantineAgentName"] as? String == "Olaz")
    }

    func testLoaderUsesInjectedDirectoryForFiles() async throws {
        let dir = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let loader = MediaLoader(cacheDirectory: dir)
        XCTAssertTrue(loader.filesDirectory.path.hasPrefix(dir.path))
    }
}

final class MediaPolicyTests: XCTestCase {
    func testDohOnlyForZaloCDNHosts() {
        for host in ["s160-26-ava-talk.zadn.vn", "res-zalo.zadn.vn", "stc-zaloprofile.zdn.vn", "chat.zalo.me",
                     "tt-convers-wpa.api.zaloapp.com", "ZADN.VN"] {
            XCTAssertTrue(MediaLoader.isZaloCDN(host), "\(host)")
        }
        for host in ["evil.com", "zadn.vn.evil.com", "notzadn.vn", "example.org", "localhost", "192.168.1.1"] {
            XCTAssertTrue(!MediaLoader.isZaloCDN(host), "\(host)")
        }
    }

    func testStableFileHash() {
        XCTAssertTrue(MediaLoader.stableHash("a") == MediaLoader.stableHash("a"))
        XCTAssertTrue(MediaLoader.stableHash("a") != MediaLoader.stableHash("b"))
    }

    func testNonCDNHostsAreNotFetchedViaDoH() async {
        let loader = MediaLoader(cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("sz-\(UUID().uuidString)"))
        do {
            _ = try await {
            try await loader.fetchViaDoH(URL(string: "https://www.apple.com/")!)
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertTrue(error is MediaLoader.LoadError) }
    }

    func testAnimatedDecodeDetectsFrames() throws {
        // Minimal 2-frame GIF built with ImageIO.
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, "com.compuserve.gif" as CFString, 2, nil))
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for _ in 0..<2 { CGImageDestinationAddImage(dest, ctx.makeImage()!, nil) }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        XCTAssertTrue(MediaLoader.decodeAnimated(data as Data) != nil)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        XCTAssertTrue(MediaLoader.decodeAnimated(rep.representation(using: .png, properties: [:])!) == nil)
    }
}

final class ImageDecodeTests: XCTestCase {
    func testDownsamplesLargeImages() throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 400, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let png = rep.representation(using: .png, properties: [:])!
        let small = try XCTUnwrap(MediaLoader.decode(png, maxPixelSize: 200))
        XCTAssertTrue(max(small.size.width, small.size.height) == 200)
        let full = try XCTUnwrap(MediaLoader.decode(png, maxPixelSize: 2000))
        XCTAssertTrue(full.size.width == 800)
        XCTAssertTrue(MediaLoader.decode(Data("not an image".utf8), maxPixelSize: 100) == nil)
    }

    func testDnsFailureClassification() {
        XCTAssertTrue(MediaLoader.isDNSFailure(URLError(.cannotFindHost)))
        XCTAssertTrue(MediaLoader.isDNSFailure(URLError(.dnsLookupFailed)))
        XCTAssertTrue(MediaLoader.isDNSFailure(URLError(.notConnectedToInternet)))   // macOS reports some DNS failures this way
        XCTAssertTrue(!MediaLoader.isDNSFailure(URLError(.cancelled)))
        XCTAssertTrue(!MediaLoader.isDNSFailure(URLError(.badServerResponse)))
    }
}

/// Live-network tests; they return early (skip) when no DoH endpoint is reachable.
final class DoHIntegrationTests: XCTestCase {
    /// Large JSON on a *.zadn.vn host whose lookups fail on some system resolvers.
    static let zaloURL = URL(string: "https://res-zalo.zadn.vn/upload/media/2020/3/26/keyword_all_v43_26_03_todo_fix_bug_root_undefined_1585216420130_679327.json")!

    private func tempLoader() -> MediaLoader {
        MediaLoader(cacheDirectory: FileManager.default.temporaryDirectory
            .appendingPathComponent("olaz-media-test-\(UUID().uuidString)"))
    }

    func testResolvesViaDoH() async throws {
        let resolver = DoHResolver()
        let addresses: [IPv4Address]
        do { addresses = try await resolver.resolve("res-zalo.zadn.vn") }
        catch DoHResolver.ResolveError.allEndpointsFailed { throw XCTSkip("No DoH endpoint reachable") }
        XCTAssertTrue(!addresses.isEmpty)
        let again = try await resolver.resolve("res-zalo.zadn.vn")      // served from TTL cache
        XCTAssertTrue(again == addresses)
        do {
            _ = try await {
            try await resolver.resolve("definitely-not-a-real-host-olaz.invalid")
        }()
            XCTFail("Expected an error")
        } catch { XCTAssertTrue(error is DoHResolver.ResolveError) }
    }

    /// TLS/SNI/cert validation against a host the system resolver handles fine (DoH IP, original hostname).
    func testPinnedConnectionValidatesCertificate() async throws {
        let resolver = DoHResolver()
        let host = "www.apple.com"
        let addresses: [IPv4Address]
        do { addresses = try await resolver.resolve(host) }
        catch DoHResolver.ResolveError.allEndpointsFailed { throw XCTSkip("No DoH endpoint reachable") }
        let response = try await PinnedHTTPSClient.get(URL(string: "https://\(host)/")!, addresses: addresses)
        XCTAssertTrue((200..<400).contains(response.status))
    }

    func testWrongHostnameIsRejected() async throws {
        let resolver = DoHResolver()
        let addresses: [IPv4Address]
        do { addresses = try await resolver.resolve("www.apple.com") }
        catch DoHResolver.ResolveError.allEndpointsFailed { throw XCTSkip("No DoH endpoint reachable") }
        // Same IPs but a hostname the certificate does not cover must fail TLS validation.
        do {
            _ = try await {
            try await PinnedHTTPSClient.get(URL(string: "https://example.invalid/")!, addresses: addresses, timeout: 8)
        }()
            XCTFail("Expected an error")
        } catch {  }
    }

    func testZaloCDNLoadsThroughDoHPath() async throws {
        let loader = tempLoader()
        let data: Data
        do { data = try await loader.fetchViaDoH(Self.zaloURL) }
        catch DoHResolver.ResolveError.allEndpointsFailed { throw XCTSkip("No DoH endpoint reachable") }
        XCTAssertTrue(data.count > 100_000)
        XCTAssertTrue((try? JSONSerialization.jsonObject(with: data)) != nil)
    }

    func testDataForURLCachesAndDedupes() async throws {
        let loader = tempLoader()
        let urls = [Self.zaloURL, Self.zaloURL, Self.zaloURL]
        let results: [Data]
        do {
            results = try await withThrowingTaskGroup(of: Data.self) { group in
                for u in urls { group.addTask { try await loader.data(for: u) } }
                return try await group.reduce(into: []) { $0.append($1) }
            }
        } catch let e as URLError where [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed].contains(e.code) { throw XCTSkip("Network unavailable: \(e.code)") }
        catch DoHResolver.ResolveError.allEndpointsFailed { throw XCTSkip("No DoH endpoint reachable") }
        XCTAssertTrue(results.count == 3 && Set(results.map(\.count)).count == 1)
        print("zalo host needed DoH on this machine:", await loader.usesDoH(host: "res-zalo.zadn.vn"))
        // Second call must come from URLCache.
        let cached = try await loader.data(for: Self.zaloURL)
        XCTAssertTrue(cached == results[0])
    }

    func testLocalFileDownloadsAndReuses() async throws {
        let loader = tempLoader()
        defer { try? FileManager.default.removeItem(at: loader.filesDirectory.deletingLastPathComponent()) }
        let file: URL
        do { file = try await loader.localFile(for: Self.zaloURL) }
        catch let e as URLError where [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed].contains(e.code) { throw XCTSkip("Network unavailable: \(e.code)") }
        catch DoHResolver.ResolveError.allEndpointsFailed { throw XCTSkip("No DoH endpoint reachable") }
        XCTAssertTrue(file.pathExtension == "json")
        XCTAssertTrue(((try? FileManager.default.attributesOfItem(atPath: file.path)[.size]) as? Int ?? 0) > 100_000)
        let reused = try await loader.localFile(for: Self.zaloURL)
        XCTAssertEqual(reused, file)
        let seen = ProgressBox()
        let withProgress = try await loader.localFile(for: Self.zaloURL, progress: { seen.add($0) })
        XCTAssertEqual(withProgress, file)
        XCTAssertTrue(seen.last == 1)
        let quarantine = try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
        XCTAssertTrue(quarantine?["LSQuarantineAgentName"] as? String == "Olaz")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: loader.filesDirectory.path).filter { $0.hasSuffix(".part") }
        XCTAssertTrue(leftovers.isEmpty)
    }
}

private final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0.0
    func add(_ fraction: Double) { lock.lock(); value = max(value, fraction); lock.unlock() }
    var last: Double { lock.lock(); defer { lock.unlock() }; return value }
}
