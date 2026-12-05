// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OhMyBubble",
    platforms: [.macOS(.v26)],
    targets: [
        // pure logic: no AppKit, no system calls, almost all tests live here
        .target(name: "BubbleCore"),
        // Darwin calls: volume info, scanner, remover
        .target(name: "BubbleScan", dependencies: ["BubbleCore"]),
        // the app; no SwiftPM resources, scripts/bundle.sh copies Resources/ into the bundle
        .executableTarget(name: "OhMyBubble", dependencies: ["BubbleCore", "BubbleScan"]),
        .testTarget(name: "BubbleCoreTests", dependencies: ["BubbleCore"]),
    ]
)
