// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VNCClient",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "VNCClient",
            path: "VNCClient",
            exclude: ["Info.plist", "VNCClient.entitlements"],
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedFramework("Network"),
            ]
        ),
    ]
)
