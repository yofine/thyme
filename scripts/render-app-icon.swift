import SwiftUI
import AppKit
@main struct RenderIcon {
    @MainActor static func main() throws {
        guard let source = NSImage(contentsOfFile: CommandLine.arguments[1]) else { fatalError("Cannot load icon source") }
        let icon = Image(nsImage: source).resizable().scaledToFill().frame(width: 1024, height: 1024)
        let renderer = ImageRenderer(content: icon); renderer.scale = 1; renderer.isOpaque = true
        guard let image = renderer.cgImage else { fatalError("Cannot render icon") }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Cannot encode icon") }
        try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    }
}
