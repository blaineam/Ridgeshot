// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "RidgeshotCore",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "RidgeshotCore", targets: ["RidgeshotCore"])
    ],
    targets: [
        .target(
            name: "RidgeshotCore",
            path: "Sources/RidgeshotCore",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "RidgeshotCoreTests",
            dependencies: ["RidgeshotCore"],
            path: "Tests/RidgeshotCoreTests",
            resources: [.copy("Resources/shooter-golden.json")]
        )
    ]
)
