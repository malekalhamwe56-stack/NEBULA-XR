// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NebulaCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "NebulaCore", targets: ["NebulaCore"])],
    targets: [
        .target(name: "NebulaCore"),
        .testTarget(name: "NebulaCoreTests", dependencies: ["NebulaCore"])
    ]
)
