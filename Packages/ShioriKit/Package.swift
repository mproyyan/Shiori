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
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.15.0")
    ],
    targets: [
        .target(
            name: "ShioriCore",
            dependencies: []
        ),
        .target(
            name: "ShioriPersistence",
            dependencies: [
                "ShioriCore",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .target(
            name: "ShioriReader",
            dependencies: ["ShioriCore"]
        ),
        .target(
            name: "ShioriDownloads",
            dependencies: ["ShioriCore", "ShioriPersistence", "ShioriReader"]
        ),
        .target(
            name: "ShioriJSRuntime",
            dependencies: [
                "ShioriCore",
                .product(name: "SwiftSoup", package: "SwiftSoup")
            ]
        ),
        .target(
            name: "ShioriExtensions",
            dependencies: ["ShioriCore", "ShioriJSRuntime", "ShioriPersistence", "ShioriReader"]
        ),
        .target(
            name: "ShioriSync",
            dependencies: ["ShioriCore", "ShioriPersistence", "ShioriExtensions"]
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
        ),
        .testTarget(
            name: "ShioriPersistenceTests",
            dependencies: ["ShioriPersistence", "ShioriCore"]
        ),
        .testTarget(
            name: "ShioriReaderTests",
            dependencies: ["ShioriReader", "ShioriCore"]
        ),
        .testTarget(
            name: "ShioriJSRuntimeTests",
            dependencies: ["ShioriJSRuntime", "ShioriCore"]
        ),
        .testTarget(
            name: "ShioriExtensionsTests",
            dependencies: ["ShioriExtensions", "ShioriJSRuntime", "ShioriPersistence", "ShioriReader", "ShioriCore"]
        ),
        .testTarget(
            name: "ShioriSyncTests",
            dependencies: ["ShioriSync", "ShioriExtensions", "ShioriJSRuntime", "ShioriPersistence", "ShioriCore"]
        ),
        .testTarget(
            name: "ShioriDownloadsTests",
            dependencies: ["ShioriDownloads", "ShioriPersistence", "ShioriReader", "ShioriCore"]
        )
    ]
)
