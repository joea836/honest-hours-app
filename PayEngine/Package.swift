// swift-tools-version: 6.0
import PackageDescription

// PayEngine: pure hours-and-pay maths (no SwiftUI, no SwiftData) so its tests run fast.
// HoursStore: the SwiftData models and the mapper from saved data to engine inputs.
// ScreenModels: what each screen shows (text and numbers), worked out without SwiftUI.
let package = Package(
    name: "PayEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PayEngine", targets: ["PayEngine"]),
        .library(name: "HoursStore", targets: ["HoursStore"]),
        .library(name: "ScreenModels", targets: ["ScreenModels"]),
    ],
    targets: [
        .target(name: "PayEngine"),
        .target(name: "HoursStore", dependencies: ["PayEngine"]),
        .target(name: "ScreenModels", dependencies: ["PayEngine"]),
        .testTarget(name: "PayEngineTests", dependencies: ["PayEngine"]),
        .testTarget(name: "HoursStoreTests", dependencies: ["HoursStore", "PayEngine"]),
        .testTarget(
            name: "ScreenModelsTests",
            dependencies: ["ScreenModels", "PayEngine"],
            resources: [.copy("Golden")]
        ),
    ]
)
