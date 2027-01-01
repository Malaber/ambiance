// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AmbianceCore",
    products: [.library(name: "AmbianceCore", targets: ["AmbianceCore"])],
    targets: [
        .target(name: "AmbianceCore"),
        .testTarget(name: "AmbianceCoreTests", dependencies: ["AmbianceCore"])
    ]
)
