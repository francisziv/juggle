// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Juggle",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Juggle",
            path: "Sources/Juggle"
        ),
        .testTarget(
            name: "JuggleTests",
            dependencies: ["Juggle"],
            path: "Tests/JuggleTests"
        )
    ]
)
