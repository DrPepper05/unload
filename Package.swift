// swift-tools-version: 6.0
import PackageDescription

// One engine (UnloadCore), two front-ends: the `unload` command-line tool (here)
// and, later, the SwiftUI app. Both call the same Core, so they always agree.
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
        .testTarget(name: "UnloadCoreTests", dependencies: ["UnloadCore"]),
    ]
)
