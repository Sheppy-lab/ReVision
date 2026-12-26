// swift-tools-version: 6.2
import PackageDescription

// Everything in ReVision that doesn't need a headset: it builds and tests on any Mac or Linux machine
// with `swift test`.
let package = Package(
    name: "ReVisionCore",
    platforms: [.visionOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "ReVisionCore", targets: ["ReVisionCore"])
    ],
    targets: [
        .target(name: "ReVisionCore"),
        .testTarget(name: "ReVisionCoreTests", dependencies: ["ReVisionCore"]),
    ]
)
