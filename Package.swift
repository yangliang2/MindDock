// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MindDock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MindDockCore",
            targets: ["MindDockCore"]
        ),
        .library(
            name: "MindDockUI",
            targets: ["MindDockUI"]
        ),
        .executable(
            name: "MindDockApp",
            targets: ["MindDockApp"]
        ),
        .executable(
            name: "MindDockTests",
            targets: ["MindDockCoreTests"]
        )
    ],
    targets: [
        .target(
            name: "MindDockCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech")
            ]
        ),
        .target(
            name: "MindDockUI",
            dependencies: ["MindDockCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
                .linkedFramework("CoreImage")
            ]
        ),
        .executableTarget(
            name: "MindDockApp",
            dependencies: ["MindDockUI", "MindDockCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .executableTarget(
            name: "MindDockCoreTests",
            dependencies: ["MindDockCore", "MindDockUI"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        )
    ]
)
