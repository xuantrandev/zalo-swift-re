import SwiftUI
import WebKit

/// Monterey's NSImage does not decode SVG. Trusted-device QR codes use SVG, so WebKit renders those locally.
struct QRCodeView: NSViewRepresentable {
    let data: Data

    func makeNSView(context: Context) -> NSView { Self.makeView(data: data) }
    func updateNSView(_ view: NSView, context: Context) {
        if let imageView = view as? NSImageView { imageView.image = NSImage(data: data) }
        if let webView = view as? WKWebView, webView.identifier?.rawValue != data.base64EncodedString() {
            Self.load(data, in: webView)
        }
    }

    static func makeView(data: Data) -> NSView {
        if let image = NSImage(data: data) {
            let view = NSImageView()
            view.image = image
            view.imageScaling = .scaleProportionallyUpOrDown
            return view
        }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        load(data, in: view)
        return view
    }

    private static func load(_ data: Data, in view: WKWebView) {
        let encoded = data.base64EncodedString()
        view.identifier = NSUserInterfaceItemIdentifier(encoded)
        view.loadHTMLString("""
            <html><head><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'"><style>
            html,body{margin:0;width:100%;height:100%;background:white}img{width:100%;height:100%;object-fit:contain;image-rendering:pixelated}
            </style></head><body><img src="data:image/svg+xml;base64,\(encoded)"></body></html>
            """, baseURL: nil)
    }
}
