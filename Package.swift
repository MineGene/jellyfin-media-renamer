// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JellyfinMediaRenamer",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "RenamerCore"),
        .executableTarget(
            name: "JellyfinMediaRenamer",
            dependencies: ["RenamerCore"]
        ),
        .testTarget(
            name: "RenamerCoreTests",
            dependencies: ["RenamerCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "AppTests",
            dependencies: ["JellyfinMediaRenamer", "RenamerCore"]
        ),
    ]
)
