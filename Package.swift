// swift-tools-version: 6.0
import PackageDescription

// One engine (UnloadCore), two front-ends: the `unload` command-line tool (here)
// and the SwiftUI app (UnloadApp). Both call the same Core, so they always agree.
let package = Package(
    name: "Unload",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "unload", targets: ["unload"]),
        .library(name: "UnloadCore", targets: ["UnloadCore"]),
    ],
    targets: [
        .target(name: "UnloadCore"),
        .executableTarget(name: "unload", dependencies: ["UnloadCore"]),
        // The Mac app. scripts/app.sh wraps it into Unload.app (with the fonts and icon).
        .executableTarget(name: "UnloadApp", dependencies: ["UnloadCore"]),
        .testTarget(name: "UnloadCoreTests", dependencies: ["UnloadCore"]),
    ]
)
