// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "HandNav",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "HandNavCore", targets: ["HandNavCore"]),
        .executable(name: "HandNav", targets: ["HandNav"])
    ],
    targets: [
        .target(
            name: "HandNavCore",
            path: "Sources/HandNavCore"
        ),
        .executableTarget(
            name: "HandNav",
            dependencies: ["HandNavCore"],
            path: "Sources/HandNav"
        ),
        .testTarget(
            name: "HandNavCoreTests",
            dependencies: ["HandNavCore"],
            path: "Tests/HandNavCoreTests"
        )
    ]
)
