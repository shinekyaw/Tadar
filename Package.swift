// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OutlineCraft",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "OutlineCraft", targets: ["OutlineCraft"])
    ],
    targets: [
        .executableTarget(
            name: "OutlineCraft",
            path: "Sources/OutlineCraft",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
