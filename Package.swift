// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "downstroke",
    platforms: [.macOS(.v26)],
    products: [
        // Hearing, words and writing at the cursor, for other apps too. It shows nothing by itself.
        .library(name: "DictationKit", targets: ["DictationKit"]),
        .library(name: "BigEars", targets: ["BigEars"]),
    ],
    traits: [
        // The large speech model. Plain `swift build` leaves it out, because it cannot compile MLX for the GPU. build.sh puts it in.
        .trait(name: "MLX"),
    ],
    dependencies: [
        // No traits: only speech recognition is linked.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: []),
        .package(url: "https://github.com/ml-explore/mlx-swift.git", exact: "0.33.1", traits: []),
        .package(url: "https://github.com/n0-computer/iroh-ffi.git", exact: "2.0.0"),
    ],
    targets: [
        .target(name: "DictationKit", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")], exclude: ["Hearing/Phone"]),
        // A target of its own, so that whoever uses only DictationKit does not get a network library.
        .target(name: "FarEars", dependencies: ["DictationKit", .product(name: "IrohLib", package: "iroh-ffi")], path: "Sources/DictationKit/Hearing/Phone"),
        // A target of its own, so that whoever uses only DictationKit does not build the large model.
        .target(name: "BigEars", dependencies: [
            "DictationKit", .product(name: "FluidAudio", package: "FluidAudio"),
            .product(name: "MLX", package: "mlx-swift", condition: .when(traits: ["MLX"])),
        ]),
        .executableTarget(name: "Downstroke", dependencies: ["DictationKit", "BigEars", "FarEars"]),
        // The keys of the keyboard for the iPhone. Xcode builds the rest of it, in the folder iPhone.
        .target(name: "Typing", path: "iPhone/Typing"),
        .testTarget(name: "TypingTests", dependencies: ["Typing"]),
        .testTarget(name: "DictationKitTests", dependencies: ["DictationKit"]),
        .testTarget(name: "FarEarsTests", dependencies: ["FarEars", "DictationKit", .product(name: "IrohLib", package: "iroh-ffi")]),
        .testTarget(name: "BigEarsTests", dependencies: ["BigEars", "DictationKit"]),
        .testTarget(name: "DownstrokeTests", dependencies: ["Downstroke", "DictationKit"]),
    ],
    swiftLanguageModes: [.v5]
)
