// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    // No AppKit in here, so it can be tested anywhere.
    .target(name: "MirrorCore"),
    .testTarget(name: "MirrorCoreTests", dependencies: ["MirrorCore"])
]
#if os(macOS)
targets.append(.executableTarget(name: "AndroidMirroring", dependencies: ["MirrorCore"]))
#endif

let package = Package(
    name: "AndroidMirroring",
    platforms: [.macOS(.v13)],
    targets: targets,
    swiftLanguageVersions: [.v5]
)
