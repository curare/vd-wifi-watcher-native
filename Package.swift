// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "vd-wifi-watcher-native",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .executable(
            name: "vd-wifi-watcher-native",
            targets: ["VDWiFiWatcherApp"]
        ),
        .executable(
            name: "vd-wifi-watcher-native-watcher",
            targets: ["VDWiFiWatcherHelper"]
        )
    ],
    targets: [
        .executableTarget(
            name: "VDWiFiWatcherApp",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Foundation"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .executableTarget(
            name: "VDWiFiWatcherHelper",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Foundation")
            ]
        )
    ]
)
