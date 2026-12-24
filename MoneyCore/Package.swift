// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MoneyCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MoneyCore", targets: ["MoneyCore", "MoneyStorage"]),
        // For the widgets, which can't open the database.
        .library(name: "MoneyRules", targets: ["MoneyCore"]),
    ],
    targets: [
        .target(name: "MoneyCore"),
        .target(name: "MoneyStorage", dependencies: ["MoneyCore"]),
        .testTarget(name: "MoneyCoreTests", dependencies: ["MoneyCore"]),
        .testTarget(name: "MoneyStorageTests", dependencies: ["MoneyStorage"]),
    ]
)
