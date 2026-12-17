// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sidetuck",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "SidetuckCore"),
        .executableTarget(name: "Sidetuck", dependencies: ["SidetuckCore"]),
        .testTarget(name: "SidetuckCoreTests", dependencies: ["SidetuckCore"]),
    ],
    swiftLanguageModes: [.v5]
)
