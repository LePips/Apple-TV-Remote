// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TVRemote",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "SimulatorInput"),
        .executableTarget(name: "TVRemote", dependencies: ["SimulatorInput"]),
        .testTarget(name: "TVRemoteTests", dependencies: ["TVRemote"])
    ]
)
