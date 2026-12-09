import Foundation

/// Finds directories that SwiftPM copies into the target's resource bundle
/// (`resources: [.copy("JSModules"), .copy("Resources")]`).
///
/// `Bundle.module` alone breaks in a hand-assembled `.app` (its generated accessor
/// looks next to the bundle URL and otherwise at an absolute `.build` path), so the
/// app bundle's `Contents/Resources` is searched first; `scripts/make-app.sh` copies
/// `Olaz_Olaz.bundle` there.
enum ResourceLocator {
    static let resourceBundleName = "Olaz_Olaz.bundle"

    /// `<resource bundle>/<subdirectory>` (e.g. `"JSModules"`, `"Resources"`), or nil.
    static func url(forSubdirectory subdirectory: String) -> URL? {
        let fm = FileManager.default
        // On Monterey a flat SwiftPM bundle containing an asset directory named Resources/ is treated
        // as an unversioned Foundation bundle. Its resourceURL points into that directory, while
        // HostScripts/ and JSModules/ remain alongside it at the bundle root. Search both layouts.
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL {
            candidates += resourceRoots(ofBundleAt: resources.appendingPathComponent(resourceBundleName))
            candidates.append(resources)
        }
        candidates += resourceRoots(ofBundleAt: Bundle.main.bundleURL.appendingPathComponent(resourceBundleName))
        for base in candidates {
            let url = base.appendingPathComponent(subdirectory, isDirectory: true)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return url
            }
        }
        // Evaluate Bundle.module only as a development fallback: its generated accessor can trap
        // when the original build directory is absent in a distributed app.
        for base in resourceRoots(ofBundleAt: Bundle.module.bundleURL) {
            let url = base.appendingPathComponent(subdirectory, isDirectory: true)
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue { return url }
        }
        return nil
    }

    static func resourceRoots(ofBundleAt url: URL) -> [URL] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        if let resources = Bundle(url: url)?.resourceURL, resources != url { return [resources, url] }
        return [url]
    }

    /// A file inside a resource subdirectory, e.g. `url(for: "vendor/libsignal-protocol.js", in: "JSModules")`.
    static func url(for relativePath: String, in subdirectory: String) -> URL? {
        guard let dir = url(forSubdirectory: subdirectory) else { return nil }
        let url = dir.appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
