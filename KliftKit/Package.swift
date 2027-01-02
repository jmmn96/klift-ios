// swift-tools-version: 6.0
import PackageDescription

// Everything that needs no screen: sign-in, tokens and API calls. It builds for macOS too,
// so `swift test` runs without a simulator.
let package = Package(
    name: "KliftKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "KliftKit", targets: ["KliftKit"])],
    targets: [
        .target(name: "KliftKit", resources: [.process("Localizable.xcstrings")]),
        .testTarget(name: "KliftKitTests", dependencies: ["KliftKit"]),
    ]
)
