// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Nab",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2"),
    ],
    targets: [
        .executableTarget(
            name: "Nab",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.defaultIsolation(MainActor.self)],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "NabTests", dependencies: ["Nab"]),
    ],
    swiftLanguageModes: [.v6]
)
