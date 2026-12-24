// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "session-pult",
    platforms: [.macOS(.v14)],
    targets: [
        // Data collection and rules. No UI, covered by tests.
        .target(name: "PultCore"),
        // The notch app and the --dump / --snapshot commands.
        .executableTarget(name: "pult", dependencies: ["PultCore"]),
        .testTarget(name: "PultCoreTests", dependencies: ["PultCore"]),
    ]
)
