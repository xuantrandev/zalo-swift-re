import XCTest
import Foundation
import AppKit
@testable import Olaz

@MainActor
private final class CloudFixture: CloudSource {
    var pages: [CloudPage] = []
    var offsets: [Int] = []
    var suspended: CheckedContinuation<CloudPage, Never>?
    var delay = false
    func cloudList(conversationId: String?, kind: CloudItemKind?, sortBySize: Bool, ascending: Bool, offset: Int, limit: Int) async -> CloudPage {
        offsets.append(offset)
        if delay { return await withCheckedContinuation { suspended = $0 } }
        return pages.removeFirst()
    }
}

final class FilesAndCloudTests: XCTestCase {
    private func item(_ id: String) -> CloudItem {
        CloudItem(id: id, kind: .photo, conversationId: "fixture", conversationName: "", size: 20, date: nil,
                  title: "", ext: "jpg", duration: 0, width: 10, height: 10)
    }
    @MainActor func testCloudPagingCountsRawRowsAndStopsRepeatedPage() async {
        let source = CloudFixture()
        source.pages = [CloudPage(items: [item("1"), item("2")], hasMore: true),
                        CloudPage(items: [item("2"), item("3")], hasMore: true),
                        CloudPage(items: [item("3")], hasMore: true)]
        let model = MontereyCloudModel()
        for reset in [true, false, false] {
            await model.load(source: source, conversationId: nil, kind: nil, bySize: false, ascending: false, reset: reset)
        }
        XCTAssertEqual(source.offsets, [0, 2, 4])
        XCTAssertEqual(model.items.map(\.id), ["1", "2", "3"])
        XCTAssertFalse(model.more)
    }
    @MainActor func testCloudFailureRetainsPageAndRetryOffset() async {
        let source = CloudFixture()
        source.pages = [CloudPage(items: [item("1")], hasMore: true), CloudPage(error: "offline"), CloudPage(items: [item("2")])]
        let model = MontereyCloudModel()
        await model.load(source: source, conversationId: nil, kind: nil, bySize: false, ascending: false, reset: true)
        await model.load(source: source, conversationId: nil, kind: nil, bySize: false, ascending: false, reset: false)
        XCTAssertEqual(model.items.map(\.id), ["1"])
        XCTAssertEqual(model.error, "offline")
        await model.load(source: source, conversationId: nil, kind: nil, bySize: false, ascending: false, reset: false)
        XCTAssertEqual(source.offsets, [0, 1, 1])
        XCTAssertEqual(model.items.map(\.id), ["1", "2"])
        XCTAssertNil(model.error)
    }
    @MainActor func testCloudInvalidationDiscardsLateAccountResponse() async {
        let source = CloudFixture(); source.delay = true
        let model = MontereyCloudModel()
        let load = Task { await model.load(source: source, conversationId: nil, kind: nil, bySize: false, ascending: false, reset: true) }
        while source.suspended == nil { await Task.yield() }
        model.invalidate()
        source.suspended?.resume(returning: CloudPage(items: [item("private")], hasMore: true))
        await load.value
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertFalse(model.loading)
        XCTAssertFalse(model.more)
    }
    @MainActor func testEditorDropStagesAttachmentsWithoutInsertingAPath() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let url = URL(fileURLWithPath: "/tmp/fixture-photo.jpg")
        pasteboard.writeObjects([url as NSURL])
        let field = ComposerTextView.FieldTextView()
        field.string = "Tiếng Việt"
        var picks: [URL] = []
        field.onFiles = { picks = $0; return true }
        XCTAssertTrue(field.consumeFileDrop(pasteboard))
        XCTAssertEqual(picks, [url])
        XCTAssertEqual(field.string, "Tiếng Việt")
        field.onFiles = { _ in false }
        XCTAssertFalse(field.consumeFileDrop(pasteboard))
    }
    func testAttachmentSelectionRejectsDirectoriesAndRemoteURLs() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("ảnh.jpg")
        try Data([1]).write(to: file)
        let picks = AttachmentSelection.files([folder, file, file, URL(string: "https://example.test/x")!], asMedia: true)
        XCTAssertEqual(picks, [PendingAttachment(url: file, asMedia: true)])
    }
    func testVideoCachesUseContainerExtensionAndRefreshChangedAliases() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["encrypted-cache", "thumbnail.jpg"] {
            let source = folder.appendingPathComponent(name)
            var data = Data([0, 0, 0, 24]); data.append(Data("ftypisom".utf8)); data.append(Data(count: 12))
            try data.write(to: source)
            let first = VideoPoster.asset(for: source).url
            XCTAssertEqual(first.pathExtension, "mp4")
            XCTAssertEqual(try Data(contentsOf: first), data)
            XCTAssertEqual(VideoPoster.asset(for: source).url, first)
            data.append(1)
            try data.write(to: source, options: .atomic)
            let changed = VideoPoster.asset(for: source).url
            XCTAssertNotEqual(changed, first)
            XCTAssertEqual(try Data(contentsOf: changed), data)
        }
    }
    func testStagedFilesKeepDisplayNameAndCannotEscapeDirectory() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1, 2, 3]).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let staged = try DownloadedFiles.stage(source, name: "../../a:b.pdf", origin: URL(string: "https://example.test/x")!)
        defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
        XCTAssertEqual(staged.lastPathComponent, "..-..-a-b.pdf")
        XCTAssertEqual(try Data(contentsOf: staged), Data([1, 2, 3]))
        XCTAssertEqual(DownloadedFiles.safeName(".."), "Tệp")
        XCTAssertEqual(DownloadedFiles.safeName("a\n/b"), "a--b")
    }
    @MainActor func testDownloadCancelDiscardsLateFailureAndAllowsRetry() async {
        let transfer = FileTransfer()
        transfer.download(URL(string: "ftp://example.test/a")!, name: "a")
        transfer.cancel()
        for _ in 0..<5 { await Task.yield() }
        XCTAssertFalse(transfer.busy)
        XCTAssertNil(transfer.error)
        transfer.download(nil, name: "a")
        XCTAssertNotNil(transfer.error)
    }
}

final class MediaResolverResetTests: XCTestCase {
    @MainActor func testResetDiscardsRememberedAndLateAccountVerdicts() async {
        let resolver = MediaResolver(maxConcurrent: 1)
        var completion: CheckedContinuation<MediaResolution, Never>?
        let load = Task {
            await resolver.resolve(key: "account-message") {
                await withCheckedContinuation { completion = $0 }
            }
        }
        while completion == nil { await Task.yield() }
        resolver.reset()
        completion?.resume(returning: .expired)
        let result = await load.value
        XCTAssertEqual(result, .unavailable)
        XCTAssertNil(resolver.known("account-message"))
        let retry = await resolver.resolve(key: "account-message") { .unsupported }
        XCTAssertEqual(retry, .unsupported)
        resolver.reset()
        XCTAssertNil(resolver.known("account-message"))
    }
}
