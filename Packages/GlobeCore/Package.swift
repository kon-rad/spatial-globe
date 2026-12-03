// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "GlobeCore", platforms: [.macOS(.v14), .visionOS(.v2)], products: [.library(name: "GlobeCore", targets: ["GlobeCore"])], targets: [.target(name: "GlobeCore"), .testTarget(name: "GlobeCoreTests", dependencies: ["GlobeCore"])])
