// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "T-MenuBar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TMenuBar", targets: ["TMenuBar"])
    ],
    targets: [
        .target(name: "MenuBarCore"),
        .executableTarget(name: "TMenuBar", dependencies: ["MenuBarCore"]),
        .testTarget(name: "MenuBarCoreTests", dependencies: ["MenuBarCore"]),
        .testTarget(name: "TMenuBarLayoutTests", dependencies: ["TMenuBar"])
    ],
    swiftLanguageModes: [.v5]
)
