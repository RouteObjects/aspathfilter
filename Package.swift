// swift-tools-version: 6.2

//===----------------------------------------------------------------------===//
//
// This source file is part of the aspathfilter project.
//
// Copyright (c) 2026 Craig A. Munro
//
// Licensed under the Apache License, Version 2.0.
// See the LICENSE file for details.
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import PackageDescription

let package = Package(
    name: "aspathfilter",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "ASPathFilterKit", targets: ["ASPathFilterKit"]),
        .executable(name: "aspathfilter", targets: ["ASPathFilterExecutable"]),
    ],
    dependencies: [
        .package(url: "https://github.com/RouteObjects/swift-cidr.git", .upToNextMinor(from: "0.11.0")),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.7.0"),
    ],
    targets: [
        .target(name: "ASPathFilterKit", dependencies: [.product(name: "CIDR", package: "swift-cidr")]),
        .target(
            name: "ASPathFilterCLI",
            dependencies: [
                "ASPathFilterKit", .product(name: "CIDR", package: "swift-cidr"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]),
        .executableTarget(name: "ASPathFilterExecutable", dependencies: ["ASPathFilterCLI"]),
        .testTarget(
            name: "ASPathFilterKitTests",
            dependencies: ["ASPathFilterKit", .product(name: "CIDR", package: "swift-cidr")]),
        .testTarget(name: "ASPathFilterCLITests", dependencies: ["ASPathFilterCLI"]),
    ],
    swiftLanguageModes: [.v6]
)
