// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "LDAPeek",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "LDAPCore",
            targets: ["LDAPCore"]
        ),
        .executable(
            name: "LDAPeekApp",
            targets: ["LDAPeekApp"]
        )
    ],
    targets: [
        .target(
            name: "LDAPCore",
            path: "Sources/LDAPCore"
        ),
        .executableTarget(
            name: "LDAPeekApp",
            dependencies: ["LDAPCore"],
            path: "Sources/LDAPeekApp"
        ),
        .testTarget(
            name: "LDAPCoreTests",
            dependencies: ["LDAPCore"],
            path: "Tests/LDAPCoreTests"
        ),
        .testTarget(
            name: "IntegrationTests",
            dependencies: ["LDAPCore"],
            path: "Tests/IntegrationTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
