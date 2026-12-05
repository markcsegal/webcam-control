// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "obsbot-control",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ObsbotKit", targets: ["ObsbotKit"]),
        .executable(name: "obsbotctl", targets: ["obsbotctl"]),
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
        .executableTarget(name: "obsbotctl", dependencies: ["ObsbotKit"]),
    ]
)
