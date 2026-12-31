// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SortBuddy",
    platforms: [.macOS(.v15)],
    targets: [
        // Scanning, planning, moving and undoing. Has no Mac dependencies, so it is testable on Linux too.
        .target(name: "SortCore"),
        .testTarget(name: "SortCoreTests", dependencies: ["SortCore"]),
    ]
)

#if os(macOS)
package.targets += [
    .executableTarget(
        name: "SortBuddy",
        dependencies: ["SortCore"],
        swiftSettings: [.swiftLanguageMode(.v5)]
    ),
    .testTarget(
        name: "SortBuddyTests",
        dependencies: ["SortBuddy", "SortCore"],
        swiftSettings: [.swiftLanguageMode(.v5)]
    ),
]
#endif
