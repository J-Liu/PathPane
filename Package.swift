// swift-tools-version: 6.0
//
// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import PackageDescription

let package = Package(
    name: "PathPane",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0"),
        // SSH/SFTP library (pure Swift)
        .package(url: "https://github.com/orlandos-nl/Citadel.git", from: "0.12.1"),
        // SMB library (pure Swift)
        .package(url: "https://github.com/kishikawakatsumi/SMBClient.git", from: "0.3.1"),
    ],
    targets: [
        .executableTarget(
            name: "PathPane",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "Citadel", package: "Citadel"),
                .product(name: "SMBClient", package: "SMBClient"),
            ],
            path: "Sources/PathPane",
            linkerSettings: [
                .unsafeFlags(["-framework", "QuickLookThumbnailing"], .when(platforms: [.macOS]))
            ]
        )
    ]
)
