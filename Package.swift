// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SwiftMCP",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SwiftMCP", targets: ["SwiftMCP"]),
    ],
    targets: [
        .target(name: "SwiftMCP"),
        .testTarget(name: "SwiftMCPTests", dependencies: ["SwiftMCP"]),
    ]
)
