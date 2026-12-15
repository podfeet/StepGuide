// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Clarify",
    platforms: [.macOS(.v15)],
    // Swift 5 mode keeps concurrency checking relaxed for AppKit interop.
    targets: [
        .executableTarget(
            name: "Clarify",
            path: "Sources/Clarify",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
