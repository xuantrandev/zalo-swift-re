import SwiftUI
import AppKit

struct MentionQuery: Equatable {
    var range: NSRange
    var text: String
}

enum MentionKey { case up, down, confirm, cancel }

final class ComposerHandle {
    weak var textView: NSTextView?

    func insertMention(_ candidate: MentionCandidate, replacing range: NSRange) {
        guard let tv = textView, let storage = tv.textStorage,
              NSMaxRange(range) <= storage.length,
              (storage.string as NSString).character(at: range.location) == 0x40 else { return }
        let label = "@" + candidate.name.replacingOccurrences(of: "\n", with: " ")
        let token = MentionToken(uid: candidate.isAll ? "-1" : candidate.id, label: label, isAll: candidate.isAll)
        let inserted = NSMutableAttributedString(string: label, attributes: ComposerTextView.tokenAttributes(token))
        inserted.append(NSAttributedString(string: " ", attributes: ComposerTextView.baseAttributes))
        guard tv.shouldChangeText(in: range, replacementString: inserted.string) else { return }
        storage.replaceCharacters(in: range, with: inserted)
        tv.didChangeText()
        tv.setSelectedRange(NSRange(location: range.location + inserted.length, length: 0))
        tv.window?.makeFirstResponder(tv)
    }
}

/// Attribute payload of an atomic mention inside the composer text.
final class MentionToken: NSObject {
    let uid: String
    let label: String
    let isAll: Bool
    init(uid: String, label: String, isAll: Bool) { self.uid = uid; self.label = label; self.isAll = isAll }
}

extension NSAttributedString.Key {
    static let zaloMention = NSAttributedString.Key("app.olaz.mention")
}

// MARK: - NSTextView-backed field

/// Multi-line field that respects the caret and IME composition (Vietnamese Telex):
/// Return sends only when there is no marked text; Shift/Option+Return inserts a newline
/// at the caret.
struct ComposerTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var mentions: [Mention]
    @Binding var height: CGFloat
    var focusTick: Int
    var handle: ComposerHandle? = nil
    var mentionsEnabled = false
    var onMentionQuery: (MentionQuery?) -> Void = { _ in }
    /// While the popover is open: ↑ ↓ Return/Tab Esc. Returns true when consumed.
    var onSuggestionKey: (MentionKey) -> Bool = { _ in false }
    var onFiles: (([URL]) -> Bool)? = nil
    var onSend: () -> Void

    static let font = NSFont.systemFont(ofSize: 14)
    static let baseAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
    /// Color of mention tokens: the accent picked in Settings (set by `ChatComposer`; an `NSColor` cannot read `.tint`).
    static var accent = NSColor(ZaloTheme.blue)
    static func tokenAttributes(_ token: MentionToken) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 14, weight: .semibold),
         .foregroundColor: accent,
         .backgroundColor: accent.withAlphaComponent(0.12),
         .zaloMention: token]
    }
    /// Sets text set from outside (restored draft) together with its mentions, rebuilding their token styling
    /// so `syncMentions` publishes them back instead of wiping them. Offsets that no longer read "@…" are skipped.
    static func setContent(_ tv: NSTextView, text: String, mentions: [Mention]) {
        tv.string = text
        tv.typingAttributes = baseAttributes
        guard let storage = tv.textStorage, !mentions.isEmpty else { return }
        let ns = text as NSString
        for m in mentions where m.pos >= 0 && m.len > 1 && m.pos + m.len <= ns.length && ns.character(at: m.pos) == 0x40 {
            let range = NSRange(location: m.pos, length: m.len)
            storage.setAttributes(tokenAttributes(MentionToken(uid: m.uid, label: ns.substring(with: range), isAll: m.isAll)), range: range)
        }
    }
    static var lineHeight: CGFloat { ceil(font.ascender - font.descender + font.leading) }
    private static let maxLines: CGFloat = 6

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let tv = FieldTextView()
        tv.delegate = context.coordinator
        tv.registerForDraggedTypes([.fileURL])
        tv.onFiles = { [weak coordinator = context.coordinator] urls in coordinator?.parent.onFiles?(urls) ?? false }
        tv.font = Self.font
        tv.textColor = .labelColor
        tv.drawsBackground = false
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.setAccessibilityLabel("Nhập tin nhắn")
        Self.setContent(tv, text: text, mentions: mentions)
        context.coordinator.parent.handle?.textView = tv
        tv.onWidthChange = { [weak coordinator = context.coordinator, weak tv] in
            guard let tv else { return }
            coordinator?.remeasure(tv)
        }

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.hasHorizontalScroller = false
        scroll.documentView = tv
        context.coordinator.lastFocusTick = focusTick
        DispatchQueue.main.async { [weak tv] in tv?.window?.makeFirstResponder(tv) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? NSTextView else { return }
        handle?.textView = tv
        if tv.string != text, tv.hasMarkedText() {
            // IME composition in progress: keep the external text until it is committed (`textDidChange`).
            context.coordinator.deferExternal(base: tv.string, text: text, mentions: mentions)
        } else if tv.string != text {
            context.coordinator.pending = nil
            Self.setContent(tv, text: text, mentions: mentions)
            tv.undoManager?.removeAllActions()
            DispatchQueue.main.async { [weak coordinator = context.coordinator, weak tv] in
                guard let tv else { return }
                coordinator?.syncMentions(tv)
                coordinator?.refreshQuery(tv)
            }
        }
        if context.coordinator.lastFocusTick != focusTick {
            context.coordinator.lastFocusTick = focusTick
            DispatchQueue.main.async { [weak tv] in tv?.window?.makeFirstResponder(tv) }
        }
        context.coordinator.remeasure(tv)
    }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextView
        var lastFocusTick = 0
        init(_ parent: ComposerTextView) { self.parent = parent }

        /// Text set from outside (restored draft) while composing: `base` is what the field held then.
        var pending: (base: String, text: String, mentions: [Mention])?

        func deferExternal(base: String, text: String, mentions: [Mention]) {
            pending = (pending?.base ?? base, text, mentions)
        }

        /// After the composition ended: the external text wins, but whatever was typed since goes first
        /// (external text is then `base` + restored tail, so only the tail is appended).
        private func applyPending(_ tv: NSTextView) {
            guard let p = pending else { return }
            pending = nil
            let current = tv.string
            let baseLen = (p.base as NSString).length, currentLen = (current as NSString).length
            var text = p.text, mentions = p.mentions
            if current != p.base, p.text.hasPrefix(p.base) {
                text = current + (p.text as NSString).substring(from: baseLen)
                mentions = currentMentions(tv) + p.mentions.filter { $0.pos >= baseLen }.map {
                    Mention(uid: $0.uid, pos: $0.pos + currentLen - baseLen, len: $0.len, isAll: $0.isAll)
                }
            }
            ComposerTextView.setContent(tv, text: text, mentions: mentions)
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if pending != nil {
                if tv.hasMarkedText() { remeasure(tv); return }
                applyPending(tv)
            }
            sanitizeTokens(tv)
            if parent.text != tv.string { parent.text = tv.string }
            syncMentions(tv)
            refreshQuery(tv)
            remeasure(tv)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            // Typing next to a mention must never extend it.
            tv.typingAttributes = ComposerTextView.baseAttributes
            refreshQuery(tv)
        }

        /// A mention is atomic: any edit touching it replaces/deletes the whole token.
        func textView(_ tv: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            guard let storage = tv.textStorage, storage.length > 0, !tv.hasMarkedText() else { return true }
            var expanded = range
            var touched = false
            storage.enumerateAttribute(.zaloMention, in: NSRange(location: 0, length: storage.length)) { value, tokenRange, _ in
                guard value != nil else { return }
                let hits = range.length == 0
                    ? range.location > tokenRange.location && range.location < NSMaxRange(tokenRange)
                    : NSIntersectionRange(range, tokenRange).length > 0
                if hits { expanded = NSUnionRange(expanded, tokenRange); touched = true }
            }
            guard touched, expanded.location != NSNotFound else { return true }
            let replacement = NSAttributedString(string: replacementString ?? "", attributes: ComposerTextView.baseAttributes)
            guard tv.shouldChangeText(in: expanded, replacementString: replacement.string) else { return false }
            storage.replaceCharacters(in: expanded, with: replacement)
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: expanded.location + replacement.length, length: 0))
            return false
        }

        /// Drops mention styling from runs that no longer read exactly "@Name".
        private func sanitizeTokens(_ tv: NSTextView) {
            guard let storage = tv.textStorage, storage.length > 0 else { return }
            var broken: [NSRange] = []
            storage.enumerateAttribute(.zaloMention, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard let token = value as? MentionToken else { return }
                if (storage.string as NSString).substring(with: range) != token.label { broken.append(range) }
            }
            guard !broken.isEmpty else { return }
            storage.beginEditing()
            for range in broken {
                storage.removeAttribute(.zaloMention, range: range)
                storage.setAttributes(ComposerTextView.baseAttributes, range: range)
            }
            storage.endEditing()
        }

        /// Publishes the current tokens as official-style mentions (UTF-16 offsets).
        func syncMentions(_ tv: NSTextView) {
            let found = currentMentions(tv)
            if parent.mentions != found { parent.mentions = found }
        }

        private func currentMentions(_ tv: NSTextView) -> [Mention] {
            guard let storage = tv.textStorage, storage.length > 0 else { return [] }
            var found: [Mention] = []
            storage.enumerateAttribute(.zaloMention, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                if let token = value as? MentionToken {
                    found.append(Mention(uid: token.uid, pos: range.location, len: range.length, isAll: token.isAll))
                }
            }
            return found
        }

        /// "@query" ending at the caret: "@" at the start or after whitespace, not inside a token.
        func refreshQuery(_ tv: NSTextView) {
            guard parent.mentionsEnabled else { return }
            var result: MentionQuery?
            let selection = tv.selectedRange()
            if selection.length == 0, let storage = tv.textStorage, selection.location <= storage.length {
                let ns = storage.string as NSString
                var index = selection.location
                let floor = max(0, selection.location - 40)
                while index > floor {
                    let unit = ns.character(at: index - 1)
                    if unit == 0x0A { break }
                    if unit == 0x40 {
                        let at = index - 1
                        let startsWord = at == 0 || CharacterSet.whitespacesAndNewlines.contains(Unicode.Scalar(ns.character(at: at - 1)) ?? "x")
                        let insideToken = storage.attribute(.zaloMention, at: at, effectiveRange: nil) != nil
                        if startsWord, !insideToken {
                            let range = NSRange(location: at, length: selection.location - at)
                            let typed = ns.substring(with: range).dropFirst()
                            if !typed.hasPrefix(" ") { result = MentionQuery(range: range, text: String(typed)) }
                        }
                        break
                    }
                    index -= 1
                }
            }
            if lastQuery != result {
                lastQuery = result
                parent.onMentionQuery(result)
            }
        }
        private var lastQuery: MentionQuery?

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): if parent.onSuggestionKey(.up) { return true }
            case #selector(NSResponder.moveDown(_:)): if parent.onSuggestionKey(.down) { return true }
            case #selector(NSResponder.insertTab(_:)): if parent.onSuggestionKey(.confirm) { return true }
            case #selector(NSResponder.cancelOperation(_:)): if parent.onSuggestionKey(.cancel) { return true }
            case #selector(NSResponder.insertNewline(_:)):
                let mods = NSApp.currentEvent?.modifierFlags ?? []
                if !mods.contains(.shift), !mods.contains(.option), !textView.hasMarkedText(),
                   parent.onSuggestionKey(.confirm) { return true }
            default: break
            }
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            let mods = NSApp.currentEvent?.modifierFlags ?? []
            if mods.contains(.shift) || mods.contains(.option) {
                textView.insertNewlineIgnoringFieldEditor(nil)
                return true
            }
            // Return confirming IME composition never reaches here, but be defensive.
            if textView.hasMarkedText() { return false }
            parent.onSend()
            return true
        }

        func remeasure(_ tv: NSTextView) {
            guard let lm = tv.layoutManager, let container = tv.textContainer else { return }
            lm.ensureLayout(for: container)
            let line = ComposerTextView.lineHeight
            let used = lm.usedRect(for: container).height
            let h = min(max(line, ceil(used)), line * ComposerTextView.maxLines)
            if abs(parent.height - h) > 0.5 {
                DispatchQueue.main.async { [weak self] in self?.parent.height = h }
            }
        }
    }

    final class FieldTextView: NSTextView {
        var onFiles: (([URL]) -> Bool)?
        private func fileURLs(_ pasteboard: NSPasteboard) -> [URL] {
            (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        }
        func consumeFileDrop(_ pasteboard: NSPasteboard) -> Bool {
            let urls = fileURLs(pasteboard)
            return !urls.isEmpty && (onFiles?(urls) ?? false)
        }
        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            if !fileURLs(sender.draggingPasteboard).isEmpty { return onFiles == nil ? [] : .copy }
            return super.draggingEntered(sender)
        }
        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
        override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
            if !fileURLs(sender.draggingPasteboard).isEmpty { return onFiles != nil }
            return super.prepareForDragOperation(sender)
        }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            if !fileURLs(sender.draggingPasteboard).isEmpty { return consumeFileDrop(sender.draggingPasteboard) }
            return super.performDragOperation(sender)
        }
        var onWidthChange: (() -> Void)?
        override func setFrameSize(_ newSize: NSSize) {
            let changed = abs(newSize.width - frame.width) > 0.5
            super.setFrameSize(newSize)
            if changed { DispatchQueue.main.async { [weak self] in self?.onWidthChange?() } }
        }
    }
}
