import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

enum Theme {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        #if os(iOS)
        return Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
        #else
        return Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
        #endif
    }
    static let canvas = Color(hex: 0xFDFDFC)
    static let chrome = Color(hex: 0xF4F3F0)
    static let muted = Color(hex: 0xF8F7F5)
    static let selected = Color(hex: 0xECEAE6)
    static let surface = Color.white
    static let border = Color(hex: 0xE3E1DC)
    static let ink = Color(hex: 0x262C25)
    static let secondary = Color(hex: 0x687067)
    static let tertiary = Color(hex: 0x96918B)
    static let accent = Color(hex: 0x415C43)
    static let violet = Color(hex: 0x7B63E8)
    static let onAccent = Color.white
    static let warning = Color(hex: 0xA34432)
    static let green = Color(hex: 0x00B867)

}
extension Color {
    init(hex: UInt32) { self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1) }
}
struct AhaMark: View {
    var size: CGFloat = 44
    var body: some View {
        Image("AhaMark").resizable().scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.25))
            .accessibilityLabel("阿哈")
    }
}
func copyText(_ text: String) {
    #if os(iOS)
    UIPasteboard.general.string = text
    #else
    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
    #endif
}
/// Shared monochrome symbols and hit areas for navigation and secondary actions.
struct ActionIcon: View {
    var name: String
    var size: CGFloat = 20
    var body: some View {
        Image(systemName: name).symbolRenderingMode(.monochrome)
            .font(.system(size: size, weight: .regular))
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}
struct ActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.ink)
            .frame(width: 44, height: 44)
            .background(configuration.isPressed ? Theme.selected : .clear, in: Circle())
            .contentShape(Circle())
            .opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.35)
    }
}
struct CircleControl: View {
    var icon: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { ActionIcon(name: icon) }
            .buttonStyle(ActionButtonStyle()).accessibilityLabel(label)
    }
}
struct QuietCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { content.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Theme.surface, in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border, lineWidth: 1)) }
}
struct ScreenshotImage: View {
    var data: Data
    var body: some View {
        #if os(iOS)
        if let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFit() }
        #else
        if let image = NSImage(data: data) { Image(nsImage: image).resizable().scaledToFit() }
        #endif
    }
}

struct ResourceGlyph: View {
    var body: some View { Image(systemName: "square.grid.2x2").font(.system(size: 22, weight: .regular)).accessibilityHidden(true) }
}
