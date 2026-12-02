// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NettoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "NettoCore", targets: ["NettoCore"])
    ],
    targets: [
        .target(name: "NettoCore"),
        .testTarget(name: "NettoCoreTests", dependencies: ["NettoCore"])
    ]
)
