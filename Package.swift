// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChordPlayTuner",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TunerCore",
            targets: ["TunerCore"]
        ),
        .library(
            name: "TunerUI",
            targets: ["TunerUI"]
        ),
        .executable(
            name: "ChordPlayPreview",
            targets: ["ChordPlayPreview"]
        )
    ],
    targets: [
        .target(
            name: "TunerCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("AVFoundation")
            ]
        ),
        .target(
            name: "TunerUI",
            dependencies: ["TunerCore"]
        ),
        .executableTarget(
            name: "ChordPlayPreview",
            dependencies: ["TunerCore", "TunerUI"]
        ),
        .testTarget(
            name: "TunerCoreTests",
            dependencies: ["TunerCore"]
        )
    ]
)
