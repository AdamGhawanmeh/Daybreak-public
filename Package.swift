// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "WakeCore", platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "WakeCore", targets: ["WakeCore"])],
    targets: [.target(name: "WakeCore"), .testTarget(name: "WakeCoreTests", dependencies: ["WakeCore"])])
