// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YTMusicMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "YTMusicMac", targets: ["YTMusicMac"])
    ],
    targets: [
        .executableTarget(
            name: "YTMusicMac",
            path: "Sources/YTMusicMac",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("WebKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Network"),
                .linkedFramework("Carbon"),
                .linkedFramework("Combine"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
