// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AjandaCore",
    defaultLocalization: "tr",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "AjandaCore", targets: ["AjandaCore"])
    ],
    targets: [
        .target(
            name: "AjandaCore",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "AjandaCoreTests",
            dependencies: ["AjandaCore"]
        )
    ]
)
