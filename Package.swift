// swift-tools-version: 6.0
import Foundation
import PackageDescription

/// Link stubs and a hand-written module interface for the private SystemBannerUI framework (see Vendor/README.md).
let vendor = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Vendor").path

// Nitsy: DDC/CI brightness control for external displays on Apple Silicon Macs.
let package = Package(
    name: "Nitsy",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "DDCKit", targets: ["DDCKit"]),
        .executable(name: "nitsy-cli", targets: ["nitsy-cli"]),
        .executable(name: "Nitsy", targets: ["Nitsy"]),
    ],
    dependencies: [
        // In-app updates. Pinned exactly: scripts/build-app.sh embeds and signs this framework in Nitsy.app.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        // Talks to monitors: discovery, MCCS frames, I2C transport, paced per-display control. No AppKit.
        .target(name: "DDCKit"),
        // The app's pure logic: display modes, key routing, brightness steps. No AppKit, no hardware; unit-tested.
        .target(name: "NitsyCore"),
        // Developer harness for DDCKit: list, probe, get, set, frames, stress.
        .executableTarget(name: "nitsy-cli", dependencies: ["DDCKit"]),
        // The menu bar app. Bundled into Nitsy.app by scripts/build-app.sh.
        // SystemBannerUI is linked weakly (and not autolinked strongly), so Nitsy still launches on a macOS without it.
        // Sparkle.framework sits in Nitsy.app/Contents/Frameworks, hence the extra rpath.
        .executableTarget(
            name: "Nitsy",
            dependencies: ["DDCKit", "NitsyCore", .product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.unsafeFlags(["-F", vendor, "-Xfrontend", "-disable-autolink-framework", "-Xfrontend", "SystemBannerUI"])],
            // -weak_framework goes to the linker through -Xlinker: only newer Swift drivers accept it directly.
            linkerSettings: [.unsafeFlags(["-F", vendor, "-Xlinker", "-weak_framework", "-Xlinker", "SystemBannerUI",
                                           "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "DDCKitTests", dependencies: ["DDCKit"]),
        .testTarget(name: "NitsyCoreTests", dependencies: ["NitsyCore"]),
    ]
)
