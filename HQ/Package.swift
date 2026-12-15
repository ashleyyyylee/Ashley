// swift-tools-version: 5.9
import PackageDescription

// HQCore (tasks, plain-words parser, repeat rules, Todoist import) is plain Foundation,
// so it builds and is tested on Linux too. The SwiftUI app itself only builds on macOS.
var products: [Product] = [
    .library(name: "HQCore", targets: ["HQCore"]),
]
var targets: [Target] = [
    .target(name: "HQCore"),
    .testTarget(name: "HQCoreTests", dependencies: ["HQCore"]),
]

#if os(macOS)
products.append(.executable(name: "HQApp", targets: ["HQApp"]))
targets.append(.executableTarget(name: "HQApp", dependencies: ["HQCore"]))
#endif

let package = Package(
    name: "HQ",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
