// swift-tools-version: 6.2
// [fork] HAPulse iOS app: everything without a user interface (models, Home Assistant and Sentinel clients, rules,
// texts, colours). Builds and tests on Linux as well (`swift test`), so it runs in the normal CI and in the lab.
// No UIKit/SwiftUI here: the Linux build enforces that.
import PackageDescription

let package = Package(
    name: "HAPulseKit",
    defaultLocalization: "en",
    platforms: [.iOS("27.0"), .macOS(.v26)],
    products: [
        .library(name: "HAPulseKit", targets: ["HAPulseKit"]),
        .library(name: "SentinelKit", targets: ["SentinelKit"]),
        .library(name: "HAPulsePush", targets: ["HAPulsePush"]),
    ],
    targets: [
        .target(
            name: "HAPulseKit",
            dependencies: ["HAPulsePush"],
            resources: [.copy("Data")]
        ),
        // What a notification carries. On its own, without texts and colours: the extension that loads the picture may
        // use only little memory.
        .target(name: "HAPulsePush"),
        // Sentinel NVR client without UI (models, URLs, requests); the player comes with the camera stages.
        .target(name: "SentinelKit", dependencies: ["HAPulseKit"]),
        .testTarget(
            name: "HAPulseKitTests",
            dependencies: ["HAPulseKit", "HAPulsePush", "SentinelKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
