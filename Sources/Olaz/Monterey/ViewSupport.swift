import SwiftUI

// The shared action views use these label initializers, introduced after Monterey.
extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, systemImage: systemImage) }
    }
}
extension Menu where Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftUI.Label(title, systemImage: systemImage) }
    }
}

struct LabeledContent<Label: View, Content: View>: View {
    let label: Label
    let content: Content
    init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.label = label(); self.content = content()
    }
    init(_ title: String, @ViewBuilder content: () -> Content) where Label == Text {
        self.label = Text(title); self.content = content()
    }
    var body: some View { HStack { label; Spacer(); content } }
}

struct ContentUnavailableView: View {
    let title: String
    let systemImage: String
    var description: Text? = nil
    init(_ title: String, systemImage: String, description: Text? = nil) {
        self.title = title; self.systemImage = systemImage; self.description = description
    }
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.largeTitle)
            Text(title).font(.headline)
            description
        }.foregroundColor(.secondary).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum ChatPalette { static let incoming = Color(nsColor: .controlBackgroundColor) }
extension View {
    func cardChrome(radius: CGFloat = 14) -> some View {
        background(ChatPalette.incoming).clipShape(RoundedRectangle(cornerRadius: radius))
    }
}
enum CardFormat {
    static let vi = Locale(identifier: "vi_VN")
    static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = vi; f.dateFormat = format; return f
    }
    static let weekday = formatter("EEEE")
    static let day = formatter("dd")
    static let month = formatter("MMMM")
    static let dateTime = formatter("EEEE dd/MM/yyyy HH:mm")
}
func nameInitials(_ name: String) -> String {
    name.split(separator: " ").suffix(2).compactMap(\.first).map(String.init).joined().uppercased()
}
