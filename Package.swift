// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "MoliuCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "MoliuCore", targets: ["MoliuCore"])],
    targets: [
        .target(name: "MoliuCore", path: "Core"),
        .testTarget(name: "MoliuCoreTests", dependencies: ["MoliuCore"], path: "Tests")
    ]
)
