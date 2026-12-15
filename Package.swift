// swift-tools-version: 5.9
import PackageDescription

// The scanning/cleaning engine is plain Foundation so it can be unit-tested anywhere.
// The SwiftUI app itself only builds on macOS.
var products: [Product] = [
    .library(name: "CleanerCore", targets: ["CleanerCore"]),
]
var targets: [Target] = [
    .target(name: "CleanerCore"),
    .testTarget(name: "CleanerCoreTests", dependencies: ["CleanerCore"]),
]

#if os(macOS)
products.append(.executable(name: "SwiftCleaner", targets: ["SwiftCleaner"]))
targets.append(.executableTarget(name: "SwiftCleaner", dependencies: ["CleanerCore"]))
#endif

let package = Package(
    name: "SwiftCleaner",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets
)
