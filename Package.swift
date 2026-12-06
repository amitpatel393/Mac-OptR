// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OptR",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "OptR", path: "Sources/OptR")
    ]
)
