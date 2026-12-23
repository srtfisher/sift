// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sift",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.8",
            traits: ["Diarizer"])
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
            dependencies: ["SiftKit"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "SiftKitTests", dependencies: ["SiftKit"]),
        .testTarget(
            name: "SiftTests",
            dependencies: ["Sift"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ]
)
