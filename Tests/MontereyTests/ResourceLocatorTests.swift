import XCTest
@testable import Olaz

final class ResourceLocatorTests: XCTestCase {
    func testAllPackagedRuntimeDirectoriesResolve() throws {
        for directory in ["HostScripts", "JSModules", "Resources"] {
            let url = try XCTUnwrap(ResourceLocator.url(forSubdirectory: directory), directory)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
        let bridge = try XCTUnwrap(ResourceLocator.url(for: "bridge.js", in: "HostScripts"))
        XCTAssertTrue(try String(contentsOf: bridge).contains("window.__zaloBridge"))
    }

    func testFlatBundleWithResourcesDirectoryKeepsSiblingScriptRoot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("OlazResources-\(UUID()).bundle")
        defer { try? FileManager.default.removeItem(at: root) }
        for directory in ["Resources", "HostScripts"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        XCTAssertTrue(ResourceLocator.resourceRoots(ofBundleAt: root).contains(root))
    }
}
