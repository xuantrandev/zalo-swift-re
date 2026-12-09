import SwiftUI
import QuickLookUI

struct LocalFilePreview: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    var body: some View {
        VStack {
            HStack { Text(url.lastPathComponent).lineLimit(1); Spacer(); Button("Đóng") { dismiss() }.keyboardShortcut(.cancelAction) }.padding()
            QuickLookFile(url: url)
        }.frame(minWidth: 620, minHeight: 440)
    }
}

struct QuickLookFile: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        view.autostarts = true
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view: QLPreviewView, context: Context) { view.previewItem = url as NSURL }
}
