import SwiftUI
import AppKit

private extension View {
    /// Chat media at `size` at most, shrinking with its aspect ratio when the chat column is narrower (a fixed frame would run
    /// past the column's edge next to the row's spacer). A grid tile (`fixed`) keeps its exact size.
    @ViewBuilder func chatMediaBox(_ size: CGSize, fixed: Bool) -> some View {
        if fixed {
            frame(width: size.width, height: size.height)
        } else {
            Color.clear
                .aspectRatio(size.width / size.height, contentMode: .fit)
                .frame(idealWidth: size.width, maxWidth: size.width)
                .overlay { self }
        }
    }
}

struct PhotoView: View {
    let url: URL?
    let width: Int
    let height: Int
    let conversationId: String
    let messageId: String
    /// Who sent it and when: the media viewer's top bar.
    let senderName: String
    let date: Date
    /// End-to-end encrypted photo: the CDN bytes are ciphertext, go through the official downloader.
    var encrypted = false
    /// Square thumbnail of this side (the inspector's media grid) instead of the chat size.
    var tile: CGFloat?
    @EnvironmentObject private var engine: ZaloEngine

    private var radius: CGFloat { tile == nil ? 16 : 8 }

    private var size: CGSize {
        if let tile { return CGSize(width: tile, height: tile) }
        let maxW: CGFloat = 280, maxH: CGFloat = 340
        guard width > 0, height > 0 else { return CGSize(width: 240, height: 180) }
        let scale = min(maxW / CGFloat(width), maxH / CGFloat(height), 1.5)
        return CGSize(width: max(80, CGFloat(width) * scale), height: max(60, CGFloat(height) * scale))
    }

    /// The thumbnail, falling back to the official loader (local copy / other source / "expired") when the CDN link is dead.
    var body: some View {
        RemoteImage(url: url, contentMode: .fill, maxPixelSize: max(size.width, size.height) * 2) {
            Rectangle().fill(.quaternary).overlay { ProgressView().controlSize(.small) }
        }
        .resolvingWith(first: encrypted) { force in
            await engine.resolveMedia(conversationId: conversationId, messageId: messageId, kind: .photo, force: force)
        }
        .onFailure { reason, retry in MediaFailureView(failure: reason, retry: retry) }
        .chatMediaBox(size, fixed: tile != nil)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onTapGesture { openViewer() }
        .accessibilityAddTraits(.isButton)
    }

    private func openViewer() {
        MediaViewer.shared.show(
            MediaViewerItem(media: .photo(url: url, width: width, height: height, encrypted: encrypted),
                            conversationId: conversationId, messageId: messageId, senderName: senderName, date: date),
            engine: engine)
    }
}

struct VideoThumb: View {
    let thumbnail: URL?
    let duration: Int
    let url: URL?
    let conversationId: String
    let messageId: String
    /// Who sent it and when: the media viewer's top bar.
    let senderName: String
    let date: Date
    /// End-to-end encrypted: the CDN holds ciphertext, so only the official download (which decrypts) can play it.
    var encrypted = false
    /// Square thumbnail of this side (the inspector's media grid) instead of the chat size.
    var tile: CGFloat?
    @EnvironmentObject private var engine: ZaloEngine

    private enum Phase: Equatable { case idle, loading, failed }
    @State private var phase: Phase = .idle
    @State private var loadTask: Task<Void, Never>?

    var body: some View {
        RemoteImage(url: thumbnail, contentMode: .fill, maxPixelSize: 520) {
            Rectangle().fill(.quaternary)
        }
        .resolvingWith(first: encrypted) { force in
            await engine.resolveMedia(conversationId: conversationId, messageId: messageId, kind: .videoThumb, force: force)
        }
        .onFailure { reason, retry in MediaFailureView(failure: reason, subject: .videoPreview, compact: true, topAligned: true, retry: retry) }
        .chatMediaBox(CGSize(width: tile ?? 260, height: tile ?? 160), fixed: tile != nil)
        .overlay { centerBadge }
        .overlay(alignment: .bottomTrailing) {
            if duration > 0 {
                Text(VideoPlayback.timeString(Double(duration))).font(.system(size: tile == nil ? 10.5 : 9.5, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, tile == nil ? 6 : 4).padding(.vertical, 2)
                    .background(.black.opacity(0.5), in: Capsule()).padding(tile == nil ? 8 : 4)
            }
        }
        .overlay(alignment: .top) {
            if phase == .failed, tile == nil {
                Text("Không thể phát video. Nhấn để thử lại.")
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.6), in: Capsule()).padding(8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: tile == nil ? 16 : 8, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: tile == nil ? 16 : 8, style: .continuous))
        .onTapGesture { start() }
        .onDisappear { loadTask?.cancel(); loadTask = nil; if phase == .loading { phase = .idle } }
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var centerBadge: some View {
        Group {
            switch phase {
            case .loading: ProgressView().controlSize(.regular)
            case .failed: Image(systemName: "arrow.clockwise").font(.system(size: 18)).foregroundStyle(.white)
            case .idle: Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white)
            }
        }
        .scaleEffect(tile == nil ? 1 : 0.6)
        .frame(width: tile == nil ? 46 : 28, height: tile == nil ? 46 : 28)
        .background(.regularMaterial, in: Circle())
    }

    private func start() {
        guard phase != .loading else { return }
        let retry = phase == .failed
        phase = .loading
        loadTask = Task {
            do {
                let playable = try await playableFile(url, retry: retry)
                try Task.checkCancellation()
                // The video's shape sizes the viewer window.
                let natural = await VideoPlayback.naturalSize(of: playable)
                try Task.checkCancellation()
                phase = .idle
                MediaViewer.shared.show(
                    MediaViewerItem(media: .video(file: playable, size: natural), conversationId: conversationId,
                                    messageId: messageId, senderName: senderName, date: date),
                    engine: engine)
            } catch {
                // Scrolling away cancels the task; that surfaces as CancellationError or URLError.cancelled.
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    phase = .idle
                } else {
                    phase = .failed
                }
            }
        }
    }

    /// The official player plays every video from the copy `downloadWithMultiSrc` saves (`resolveMedia` kind `.video`), which
    /// decrypts an E2EE video and falls back to Zalo Cloud. Other videos come straight from the CDN first (no wait behind the
    /// photo resolver's queue) and go the official way only when that fails or does not yield a video file.
    private func playableFile(_ url: URL?, retry: Bool) async throws -> URL {
        if !encrypted, let url = url {
            do {
                let file = try await MediaLoader.shared.localFile(for: url)
                try Task.checkCancellation()
                let playable = try await Task.detached(priority: .userInitiated) { () throws -> URL? in
                    VideoPoster.isVideo(file) ? try Self.playableCopy(of: file) : nil
                }.value
                if let playable { return playable }
            } catch {
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            }
        }
        guard case .file(let file) = await engine.resolveMedia(conversationId: conversationId, messageId: messageId, kind: .video, force: retry) else {
            throw URLError(.cannotOpenFile)
        }
        return file
    }

    /// AVFoundation sniffs the container from the extension; cached downloads of extension-less
    /// URLs get an `.mp4` hard link (or copy) alongside.
    nonisolated private static func playableCopy(of file: URL) throws -> URL {
        guard file.pathExtension.isEmpty else { return file }
        let fm = FileManager.default
        let linked = file.appendingPathExtension("mp4")
        func size(_ u: URL) -> Int64? { (try? fm.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.int64Value }
        let expected = size(file)
        if fm.fileExists(atPath: linked.path) {
            if expected != nil, size(linked) == expected { return linked }
            try? fm.removeItem(at: linked)            // truncated or stale copy
        }
        do {
            try fm.linkItem(at: file, to: linked)
        } catch {
            let temp = linked.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).part")
            do {
                try fm.copyItem(at: file, to: temp)
                guard size(temp) == expected else { throw CocoaError(.fileWriteUnknown) }
                try fm.moveItem(at: temp, to: linked)
            } catch {
                try? fm.removeItem(at: temp)
                try? fm.removeItem(at: linked)
                throw error
            }
        }
        return linked
    }
}

