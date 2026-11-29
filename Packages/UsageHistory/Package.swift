// swift-tools-version: 6.0
// What the switcher ranks by: how often and how recently windows and apps were used.
import PackageDescription

let package = Package(
    name: "UsageHistory",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "UsageHistory", targets: ["UsageHistory"]),
    ],
    targets: [
        .target(name: "UsageHistory"),
        .testTarget(name: "UsageHistoryTests", dependencies: ["UsageHistory"]),
    ]
)
