import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct PendingAttachment: Identifiable, Equatable {
    var id: URL { url }
    let url: URL
    let asMedia: Bool
}

enum AttachmentSelection {
    static func files(_ urls: [URL], asMedia: Bool) -> [PendingAttachment] {
        var seen = Set<URL>()
        return urls.compactMap { url in
            guard url.isFileURL, seen.insert(url).inserted,
                  let values = try? url.resourceValues(forKeys: [.isRegularFileKey]), values.isRegularFile == true else { return nil }
            return PendingAttachment(url: url, asMedia: asMedia)
        }
    }
}

/// A cancelled download leaves no destination file; retries use the loader's existing atomic path.
@MainActor
final class FileTransfer: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var local: URL?
    @Published private(set) var error: String?
    private var task: Task<Void, Never>?
    private var generation = UUID()

    func cancel() {
        generation = UUID()
        task?.cancel(); task = nil; busy = false
    }

    func download(_ url: URL?, name: String) {
        guard !busy else { return }
        guard let url = url else { error = "Chưa có địa chỉ tải tệp."; return }
        busy = true; error = nil; progress = 0
        let token = UUID(); generation = token
        task = Task { [weak self] in
            do {
                let cached = try await MediaLoader.shared.localFile(for: url) { [weak self] value in
                    Task { @MainActor [weak self] in
                        guard let self = self, self.generation == token else { return }
                        self.progress = value
                    }
                }
                try Task.checkCancellation()
                guard let self = self, self.generation == token else { return }
                // Give Quick Look / Finder the sender's name while keeping it inside an app-owned directory.
                self.local = try DownloadedFiles.stage(cached, name: name, origin: url)
                self.busy = false; self.task = nil
            } catch {
                guard let self = self, self.generation == token else { return }
                self.busy = false; self.task = nil
                if !Task.isCancelled { self.error = "Không tải được tệp. Hãy thử lại." }
            }
        }
    }
}

enum DownloadedFiles {
    static let stagingRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Olaz/previews", isDirectory: true)

    static func purgeAll() { try? FileManager.default.removeItem(at: stagingRoot) }

    static func safeName(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
        return cleaned.isEmpty || cleaned == "." || cleaned == ".." ? "Tệp" : String(cleaned.prefix(180))
    }

    static func stage(_ file: URL, name: String, origin: URL) throws -> URL {
        let root = stagingRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let destination = root.appendingPathComponent(safeName(name))
        do {
            try FileManager.default.copyItem(at: file, to: destination)
            MediaLoader.applyQuarantine(to: destination, origin: origin)
            return destination
        } catch { try? FileManager.default.removeItem(at: root); throw error }
    }

    @MainActor static func save(_ source: URL, name: String) async -> String? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = safeName(name)
        let answer = await withCheckedContinuation { (c: CheckedContinuation<NSApplication.ModalResponse, Never>) in
            panel.begin { c.resume(returning: $0) }
        }
        guard answer == .OK, let destination = panel.url else { return nil }
        return await Task.detached(priority: .utility) {
            let fm = FileManager.default
            do {
                let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
                defer { try? fm.removeItem(at: folder) }
                let temporary = folder.appendingPathComponent(destination.lastPathComponent)
                try fm.copyItem(at: source, to: temporary)
                if fm.fileExists(atPath: destination.path) { _ = try fm.replaceItemAt(destination, withItemAt: temporary) }
                else { try fm.moveItem(at: temporary, to: destination) }
                return nil
            } catch { return "Không lưu được tệp: \(error.localizedDescription)" }
        }.value
    }
}

struct MontereyFileCard: View {
    let name: String
    let size: Int64
    let url: URL?
    var encrypted = false
    @StateObject private var transfer = FileTransfer()
    @State private var preview = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(name, systemImage: "doc").lineLimit(2)
            if size > 0 { Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)).font(.caption).foregroundColor(.secondary) }
            if encrypted {
                Text("Chưa hỗ trợ tải tệp mã hóa trong giao diện này.").font(.caption)
            } else if transfer.busy {
                ProgressView(value: transfer.progress)
                Button("Hủy tải") { transfer.cancel() }
            } else if let local = transfer.local {
                HStack {
                    Button("Xem trước") { preview = true }
                    Button("Finder") { NSWorkspace.shared.activateFileViewerSelecting([local]) }
                    Button("Lưu về…") { Task { note = await DownloadedFiles.save(local, name: name) } }
                }
            } else {
                Button(transfer.error == nil ? "Tải tệp" : "Thử lại") { transfer.download(url, name: name) }
            }
            if let error = transfer.error { Text(error).font(.caption).foregroundColor(.red) }
            if let note = note { Text(note).font(.caption).foregroundColor(.red) }
        }
        .sheet(isPresented: $preview) {
            if let local = transfer.local { LocalFilePreview(url: local) }
        }
        .onDisappear { transfer.cancel() }
    }
}
