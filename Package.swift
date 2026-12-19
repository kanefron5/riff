// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Riff",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Riff", resources: [.copy("AudioModel")]),
        .testTarget(name: "RiffTests", dependencies: ["Riff"])
    ],
    swiftLanguageModes: [.v5]
)
