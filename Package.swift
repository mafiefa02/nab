// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Nab",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Nab",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "NabTests", dependencies: ["Nab"]),
    ],
    swiftLanguageModes: [.v6]
)
