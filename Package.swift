// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "SquawkletCore"),
    .testTarget(name: "SquawkletCoreTests", dependencies: ["SquawkletCore"]),
]
var products: [Product] = []

// The app itself needs AppKit; the core also builds and tests on Linux.
#if os(macOS)
targets.append(.executableTarget(name: "Squawklet", dependencies: ["SquawkletCore"]))
products.append(.executable(name: "Squawklet", targets: ["Squawklet"]))
#endif

let package = Package(name: "Squawklet", platforms: [.macOS(.v14)], products: products, targets: targets)
