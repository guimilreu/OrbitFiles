// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OrbitMarkdown",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "OrbitMarkdown", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "OrbitMarkdownTests", dependencies: ["OrbitMarkdown"], swiftSettings: [.defaultIsolation(MainActor.self)])
    ]
)
