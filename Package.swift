// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    // OSに依存しない判定ロジック。LinuxでもmacOSでもテストできる。
    .target(name: "ZoneCore"),
    .testTarget(name: "ZoneCoreTests", dependencies: ["ZoneCore"]),
]
#if os(macOS)
targets.append(.executableTarget(name: "Masume", dependencies: ["ZoneCore"]))
#endif

let package = Package(name: "Masume", platforms: [.macOS(.v13)], targets: targets)
