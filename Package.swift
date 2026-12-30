// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    // Decision logic that does not depend on the OS. Can be tested on both Linux and macOS.
    .target(name: "ZoneCore"),
    .testTarget(name: "ZoneCoreTests", dependencies: ["ZoneCore"]),
]
#if os(macOS)
targets.append(.executableTarget(name: "Masume", dependencies: ["ZoneCore"]))
#endif

let package = Package(name: "Masume", platforms: [.macOS(.v13)], targets: targets)
