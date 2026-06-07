// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceIn",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "VoiceIn", targets: ["VoiceIn"]),
    ],
    targets: [
        .executableTarget(
            name: "VoiceIn",
            path: "Sources/VoiceIn",
            swiftSettings: [
                .unsafeFlags(["-enable-experimental-feature", "StrictConcurrency"])
            ]
        ),
    ]
)
