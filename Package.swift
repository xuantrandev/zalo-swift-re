// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "Olaz",
    platforms: [.macOS(.v12)],
    targets: [
        .target(name: "PlatformSupport"),
        .executableTarget(
            name: "Olaz",
            dependencies: ["PlatformSupport"],
            path: "Sources/Olaz",
            exclude: ["App", "Shell", "Views", "Theme.swift", "Models.swift"],
            resources: [.copy("JSModules"), .copy("Resources"), .copy("HostScripts")]
        ),
        .testTarget(
            name: "OlazTests",
            dependencies: ["Olaz"],
            path: "Tests/MontereyTests"
        )
    ]
)
