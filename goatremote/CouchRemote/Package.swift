// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CouchRemote",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "CouchRemote", targets: ["CouchRemote"])
    ],
    targets: [
        .target(
            name: "MultitouchSupportShim",
            path: "Sources/MultitouchSupportShim",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("include")
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-F", "/System/Library/PrivateFrameworks",
                    "-framework", "MultitouchSupport"
                ])
            ]
        ),
        .target(
            name: "OpusDecode",
            path: "Sources/OpusDecode",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-I/opt/homebrew/include"])
            ],
            linkerSettings: [
                .linkedLibrary("opus"),
                .unsafeFlags([
                    "-L/opt/homebrew/lib",
                    "-Xlinker", "-rpath", "-Xlinker", "/opt/homebrew/lib"
                ])
            ]
        ),
        .target(
            name: "CouchRemoteCore",
            path: "Sources/CouchRemoteCore"
        ),
        .executableTarget(
            name: "CouchRemote",
            dependencies: ["CouchRemoteCore", "MultitouchSupportShim", "OpusDecode"],
            path: "Sources/CouchRemote",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("QuartzCore"),
                .unsafeFlags([
                    "-F", "/System/Library/PrivateFrameworks",
                    "-framework", "MultitouchSupport"
                ])
            ]
        ),
        .testTarget(
            name: "CouchRemoteCoreTests",
            dependencies: ["CouchRemoteCore"],
            path: "Tests/CouchRemoteCoreTests"
        )
    ]
)
