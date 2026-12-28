// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sift",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.8",
            traits: ["Diarizer"]),
        .package(url: "https://github.com/sparkle-project/Sparkle.git", from: "2.11.1"),
    ],
    targets: [
        .binaryTarget(name: "SiftCoreFFI", path: "Frameworks/SiftCoreFFI.xcframework"),
        .target(
            name: "SiftCore",
            dependencies: ["SiftCoreFFI"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "SiftKit",
            dependencies: ["SiftCore", .product(name: "FluidAudio", package: "FluidAudio")]
        ),
        .executableTarget(
            name: "Sift",
            dependencies: ["SiftKit", .product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]
        ),
        .testTarget(name: "SiftKitTests", dependencies: ["SiftKit"]),
        .testTarget(
            name: "SiftTests",
            dependencies: ["Sift"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
