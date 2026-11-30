// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ComposeProfileClaimKit",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
        .tvOS(.v16),
        .watchOS(.v9)
    ],
    products: [
        .library(name: "ComposeProfileClaimKit", targets: ["ComposeProfileClaimKit"]),
        .executable(name: "ComposeProfileClaimDemo", targets: ["ComposeProfileClaimDemo"])
    ],
    targets: [
        .target(name: "ComposeProfileClaimKit"),
        .executableTarget(name: "ComposeProfileClaimDemo", dependencies: ["ComposeProfileClaimKit"]),
        .testTarget(name: "ComposeProfileClaimKitTests", dependencies: ["ComposeProfileClaimKit"])
    ],
    swiftLanguageModes: [.v6]
)
