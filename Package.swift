// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "StepGuide",
    platforms: [.macOS(.v15)],
    // Swift 5 mode keeps concurrency checking relaxed for AppKit interop.
    targets: [
        .executableTarget(
            name: "StepGuide",
            path: "Sources/StepGuide",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
