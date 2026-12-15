// swift-tools-version: 5.9
import PackageDescription

// The scanning/cleaning engine is plain Foundation so it can be unit-tested anywhere.
// The SwiftUI app itself only builds on macOS.
var products: [Product] = [
    .library(name: "DustpanCore", targets: ["DustpanCore"]),
]
var targets: [Target] = [
    .target(name: "DustpanCore"),
    .testTarget(name: "DustpanCoreTests", dependencies: ["DustpanCore"]),
]

#if os(macOS)
products.append(.executable(name: "Dustpan", targets: ["Dustpan"]))
targets.append(.executableTarget(name: "Dustpan", dependencies: ["DustpanCore"]))
#endif

let package = Package(
    name: "Dustpan",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets
)
