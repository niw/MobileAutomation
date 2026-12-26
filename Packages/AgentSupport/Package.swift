// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "AgentSupport",
    platforms: [
        .macOS(.v26),
        .iOS(.v26)
    ],
    products: [
        .library(
            name: "AgentSupport",
            targets: [
                "AgentSupport",
            ]
        ),
        .library(
            name: "AppSupport",
            targets: [
                "AppSupport",
            ]
        ),
        .library(
            name: "VoiceSupport",
            targets: [
                "VoiceSupport",
            ]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/stasel/WebRTC", exact: "159.0.0"),
    ],
    targets: [
        .target(
            name: "AgentSupport"
        ),
        .target(
            name: "AppSupport"
        ),
        .target(
            name: "VoiceSupport",
            dependencies: [
                .product(name: "WebRTC", package: "WebRTC"),
            ]
        ),
        .testTarget(
            name: "AgentSupportTests",
            dependencies: [
                "AgentSupport",
            ]
        ),
        .testTarget(
            name: "VoiceSupportTests",
            dependencies: [
                "VoiceSupport",
                .product(name: "WebRTC", package: "WebRTC"),
            ]
        ),
    ]
)
