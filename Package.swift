// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "autoCut",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AutoCutCore", targets: ["AutoCutCore"]),
        .executable(name: "AutoCut", targets: ["AutoCut"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "AutoCutCore",
            path: "AutoCutCore/Sources/AutoCutCore"
        ),
        .executableTarget(
            name: "AutoCut",
            dependencies: [
                "AutoCutCore",
            ],
            path: "AutoCut/Sources/AutoCut",
            resources: [
                .process("../../Resources"),
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "AutoCut/Info.plist",
                ], .when(platforms: [.macOS])),
            ]
        ),
        .testTarget(
            name: "AutoCutCoreTests",
            dependencies: ["AutoCutCore"],
            path: "AutoCutCore/Tests/AutoCutCoreTests"
        ),
    ]
)
