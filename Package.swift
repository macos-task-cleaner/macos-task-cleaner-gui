// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "macos-task-cleaner-gui",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "TaskCleanerCore", targets: ["TaskCleanerCore"]),
        .executable(name: "TaskCleanerGUI", targets: ["TaskCleanerGUI"])
    ],
    targets: [
        .target(
            name: "TaskCleanerCore",
            path: "Modules/TaskCleanerCore"
        ),
        .executableTarget(
            name: "TaskCleanerGUI",
            dependencies: ["TaskCleanerCore"],
            path: "Sources"
        ),
        .testTarget(
            name: "TaskCleanerCoreTests",
            dependencies: ["TaskCleanerCore"],
            path: "Tests/TaskCleanerCoreTests"
        )
    ]
)
