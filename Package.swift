// swift-tools-version: 6.0
//
// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import PackageDescription

let package = Package(
    name: "PathPane",
    platforms: [
        .macOS(.v13)
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0")
    ],
    targets: [
        .executableTarget(
            name: "PathPane",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/PathPane",
            linkerSettings: [
                .unsafeFlags(["-framework", "QuickLookThumbnailing"], .when(platforms: [.macOS]))
            ]
        )
    ]
)
