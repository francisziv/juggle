// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Juggle",
    platforms: [.macOS(.v13)],
    dependencies: [
        // Updates for the signed app people download (see docs/RELEASING.md). It does nothing in a build from
        // source: Juggle starts it only when the app's Info.plist names a feed and a key (Updates.swift).
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")
    ],
    targets: [
        .executableTarget(
            name: "Juggle",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Juggle",
            // In Juggle.app the framework sits in Contents/Frameworks (scripts/bundle.sh puts it there); a bare
            // build (the end-to-end tests run one) finds it beside the executable.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                                           "-Xlinker", "-rpath", "-Xlinker", "@executable_path"])]
        ),
        .testTarget(
            name: "JuggleTests",
            dependencies: ["Juggle"],
            path: "Tests/JuggleTests"
        )
    ]
)
