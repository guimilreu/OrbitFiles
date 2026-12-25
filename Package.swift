// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OrbitFiles",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "OrbitFiles", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "OrbitFilesTests", dependencies: ["OrbitFiles"], swiftSettings: [.defaultIsolation(MainActor.self)])
    ]
)
