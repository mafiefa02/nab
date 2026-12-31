// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cuplik",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "Cuplik",
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "CuplikTests", dependencies: ["Cuplik"]),
    ],
    swiftLanguageModes: [.v6]
)
