// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "RideApache",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // An xtool project should contain exactly one library product,
        // representing the main app.
        .library(
            name: "RideApache",
            targets: ["RideApache"]
        ),
    ],
    dependencies: [
        .package(path: "../Core"),
    ],
    targets: [
        .target(
            name: "RideApache",
            dependencies: [.product(name: "RideApacheCore", package: "Core")]
        ),
    ]
)
