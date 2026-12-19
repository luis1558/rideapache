// swift-tools-version: 6.0

import PackageDescription

// Pure Swift logic (Foundation only): frames, parsers, policies.
// Runs on Linux with `swift test`.
let package = Package(
    name: "RideApacheCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "RideApacheCore", targets: ["RideApacheCore"])],
    targets: [
        .target(name: "RideApacheCore"),
        .testTarget(name: "RideApacheCoreTests", dependencies: ["RideApacheCore"]),
    ]
)
