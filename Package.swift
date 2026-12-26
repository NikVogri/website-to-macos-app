// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WebsiteToApp",
    platforms: [.macOS(.v14)],
    targets: [
        // Types used by both programs.
        .target(name: "Shared"),
        // The program copied into every generated app.
        .executableTarget(name: "WebAppShell", dependencies: ["Shared"]),
        // The app that generates other apps.
        .executableTarget(name: "WebsiteToApp", dependencies: ["Shared"]),
        .testTarget(name: "SharedTests", dependencies: ["Shared"]),
    ]
)
