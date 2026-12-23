// swift-tools-version: 6.2
// [fork] HAPulse iOS app: camera pictures and sound over WebRTC, iOS only (Linux CI never builds it). WebRTC is Google's
// unmodified build from github.com/stasel/WebRTC (BSD, WebRTC-LICENSE.txt), pinned by the checksum of its file: a new
// version = new address and checksum here (`swift package compute-checksum`), then the probe again.
import PackageDescription

let package = Package(
    name: "HAPulseVideo",
    platforms: [.iOS("27.0")],
    products: [
        .library(name: "HAPulseVideo", targets: ["HAPulseVideo"]),
    ],
    dependencies: [
        .package(path: "../HAPulseKit"),
    ],
    targets: [
        .binaryTarget(name: "WebRTC", url: "https://github.com/stasel/WebRTC/releases/download/159.0.0/WebRTC-M159.xcframework.zip",
                      checksum: "34c3be7fbb40818e1f56215d58998811771692c8324d4583a1237ecc6fbaffa7"),
        .target(name: "HAPulseVideo", dependencies: ["WebRTC", .product(name: "SentinelKit", package: "HAPulseKit"), "HAPulseKit"]),
    ]
)
