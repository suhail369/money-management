// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MoneyCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "MoneyCore", targets: ["MoneyCore"])],
    targets: [
        .target(name: "MoneyCore"),
        .testTarget(name: "MoneyCoreTests", dependencies: ["MoneyCore"]),
    ]
)
