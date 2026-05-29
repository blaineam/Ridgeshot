// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "RidgeshotCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "RidgeshotCore", targets: ["RidgeshotCore"])
    ],
    targets: [
        .target(
            name: "RidgeshotCore",
            path: "Sources/RidgeshotCore"
        ),
        .testTarget(
            name: "RidgeshotCoreTests",
            dependencies: ["RidgeshotCore"],
            path: "Tests/RidgeshotCoreTests"
        )
    ]
)
