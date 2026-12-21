// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "ShioriKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v15)
    ],
    products: [
        .library(name: "ShioriCore", targets: ["ShioriCore"]),
        .library(name: "ShioriPersistence", targets: ["ShioriPersistence"]),
        .library(name: "ShioriReader", targets: ["ShioriReader"]),
        .library(name: "ShioriDownloads", targets: ["ShioriDownloads"]),
        .library(name: "ShioriJSRuntime", targets: ["ShioriJSRuntime"]),
        .library(name: "ShioriExtensions", targets: ["ShioriExtensions"]),
        .library(name: "ShioriSync", targets: ["ShioriSync"]),
        .library(name: "ShioriLocalFiles", targets: ["ShioriLocalFiles"]),
        .library(name: "ShioriUI", targets: ["ShioriUI"])
    ],
    targets: [
        .target(
            name: "ShioriCore",
            dependencies: []
        ),
        .target(
            name: "ShioriPersistence",
            dependencies: ["ShioriCore"]
        ),
        .target(
            name: "ShioriReader",
            dependencies: ["ShioriCore"]
        ),
        .target(
            name: "ShioriDownloads",
            dependencies: ["ShioriCore", "ShioriPersistence"]
        ),
        .target(
            name: "ShioriJSRuntime",
            dependencies: ["ShioriCore"]
        ),
        .target(
            name: "ShioriExtensions",
            dependencies: ["ShioriCore", "ShioriJSRuntime", "ShioriPersistence"]
        ),
        .target(
            name: "ShioriSync",
            dependencies: ["ShioriCore", "ShioriPersistence"]
        ),
        .target(
            name: "ShioriLocalFiles",
            dependencies: ["ShioriCore"]
        ),
        .target(
            name: "ShioriUI",
            dependencies: ["ShioriCore"]
        ),
        .testTarget(
            name: "ShioriCoreTests",
            dependencies: ["ShioriCore"]
        )
    ]
)
