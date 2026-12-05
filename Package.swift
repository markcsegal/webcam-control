// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "webcam-control",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ObsbotKit", targets: ["ObsbotKit"]),
        .executable(name: "webcamctl", targets: ["webcamctl"]),
        .executable(name: "WebcamControl", targets: ["WebcamControl"]),
        .executable(name: "WebcamControlStreamDeck", targets: ["WebcamControlStreamDeck"]),
    ],
    targets: [
        // Thin C shim over IOKit's USB device interface (control transfers + descriptors).
        .target(
            name: "CUVC",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        .target(name: "ObsbotKit", dependencies: ["CUVC"]),
        .executableTarget(name: "webcamctl", dependencies: ["ObsbotKit"]),
        // Menu bar app. Package with scripts/build-app.sh to get a proper .app bundle.
        .executableTarget(name: "WebcamControl", dependencies: ["ObsbotKit"]),
        // Stream Deck plugin (native binary). Package with scripts/build-plugin.sh.
        .executableTarget(name: "WebcamControlStreamDeck", dependencies: ["ObsbotKit"]),
    ]
)
