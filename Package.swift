// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Untak",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "UntakCore"),
        .executableTarget(name: "Untak", dependencies: ["UntakCore"]),
        .testTarget(name: "UntakCoreTests", dependencies: ["UntakCore"]),
    ]
)
