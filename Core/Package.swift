// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PoloCore",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [.library(name: "PoloCore", targets: ["PoloCore"])],
    targets: [
        .target(name: "PoloCore"),
        .testTarget(name: "PoloCoreTests", dependencies: ["PoloCore"]),
    ]
)
