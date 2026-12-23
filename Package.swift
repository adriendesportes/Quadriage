// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Quadriage",
    platforms: [.macOS(.v14)],
    targets: [
        // Modèle et géométrie, sans interface : tout ce qui se teste.
        .target(name: "QuadriageCore"),
        .executableTarget(name: "Quadriage", dependencies: ["QuadriageCore"]),
        .testTarget(name: "QuadriageCoreTests", dependencies: ["QuadriageCore"]),
    ]
)
