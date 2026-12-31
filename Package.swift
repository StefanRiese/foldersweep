// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FolderSweep",
    platforms: [.macOS(.v15)],
    targets: [
        // Scanning, planning, moving and undoing. Has no Mac dependencies, so it is testable on Linux too.
        .target(name: "FolderCore"),
        .testTarget(name: "FolderCoreTests", dependencies: ["FolderCore"]),
    ]
)

#if os(macOS)
package.targets += [
    .executableTarget(
        name: "FolderSweep",
        dependencies: ["FolderCore"],
        swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(
        name: "FolderSweepTests",
        dependencies: ["FolderSweep", "FolderCore"],
        swiftSettings: [.swiftLanguageMode(.v5)]
    ),
]
#endif
