// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AUTOGIO_PIOS",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "PIOSCore", targets: ["PIOSCore"]),
        .executable(name: "pios", targets: ["PIOSCLI"]),
        .executable(name: "PIOSApp", targets: ["PIOSApp"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "PIOSCore",
            dependencies: [],
            path: "Sources/PIOSCore",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("IOKit"),
                .linkedFramework("EventKit"),
                .linkedFramework("Network"),
                .linkedFramework("Security"),
            ]
        ),
        .executableTarget(
            name: "PIOSCLI",
            dependencies: ["PIOSCore"],
            path: "Sources/PIOSCLI"
        ),
        .executableTarget(
            name: "PIOSApp",
            dependencies: ["PIOSCore"],
            path: "Sources/PIOSApp",
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("Charts"),
            ]
        ),
        .testTarget(
            name: "PIOSCoreTests",
            dependencies: ["PIOSCore"],
            path: "Tests/PIOSCoreTests"
        ),
    ]
)
