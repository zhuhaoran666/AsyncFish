// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AsyncFish",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AsyncFish"),
        .testTarget(name: "AsyncFishTests", dependencies: ["AsyncFish"])
    ]
)
