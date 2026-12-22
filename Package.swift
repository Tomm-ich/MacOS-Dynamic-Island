// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Eiland",
    platforms: [.macOS("14.4")],
    targets: [
        .target(name: "EilandCore"),
        .executableTarget(name: "Eiland", dependencies: ["EilandCore"]),
        .executableTarget(name: "EilandCLI", dependencies: ["EilandCore"]),
        .testTarget(name: "EilandCoreTests", dependencies: ["EilandCore"]),
        .testTarget(name: "EilandTests", dependencies: ["Eiland", "EilandCore", "EilandCLI"]),
    ]
)
