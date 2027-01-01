// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "openwhisper",
    platforms: [.macOS(.v26)],
    products: [
        // Hearing, words and writing at the cursor, for other apps too. It shows nothing by itself.
        .library(name: "DictationKit", targets: ["DictationKit"]),
    ],
    dependencies: [
        // No traits: only speech recognition is linked.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: []),
    ],
    targets: [
        .target(name: "DictationKit", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
        .executableTarget(name: "OpenWhisper", dependencies: ["DictationKit"]),
        .testTarget(name: "DictationKitTests", dependencies: ["DictationKit"]),
        .testTarget(name: "OpenWhisperTests", dependencies: ["OpenWhisper", "DictationKit"]),
    ],
    swiftLanguageModes: [.v5]
)
