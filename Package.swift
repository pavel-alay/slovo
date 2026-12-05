// swift-tools-version: 6.2
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Slovo",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "Vendor/BobukKit")],
    targets: [
        // Pure logic: language guess, timing, correction, DeepL coding, dictionary text, learn CSV, settings.
        .target(name: "SlovoCore", dependencies: [.product(name: "BobukCore", package: "BobukKit")], swiftSettings: v5),
        .executableTarget(
            name: "Slovo",
            dependencies: [
                "SlovoCore",
                .product(name: "BobukCore", package: "BobukKit"),
                .product(name: "BobukSystem", package: "BobukKit"),
                .product(name: "BobukUI", package: "BobukKit"),
            ],
            swiftSettings: v5
        ),
        .testTarget(name: "SlovoCoreTests", dependencies: ["SlovoCore"], swiftSettings: v5),
    ]
)
