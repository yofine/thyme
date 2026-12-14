// swift-tools-version: 5.9
import PackageDescription

// The macOS preview shares the same renderer and dependency as the iOS target.
let package = Package(
    name: "AhaPreview",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/gonzalezreal/swift-markdown-ui", exact: "2.4.1")
    ],
    targets: [
        .executableTarget(
            name: "StarlightPreview",
            dependencies: [.product(name: "MarkdownUI", package: "swift-markdown-ui")],
            path: "Starlight",
            exclude: ["Info.plist", "Assets.xcassets", "agent-runtime.tar.gz", "en.lproj", "zh-Hans.lproj", "Connectors"]
        )
    ]
)
