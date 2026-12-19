// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenSkyDive",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "OpenSkyDive", targets: ["OpenSkyDive"])],
    targets: [.executableTarget(name: "OpenSkyDive")]
)
