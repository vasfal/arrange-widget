// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ArrangeDisplays",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ArrangeDisplays",
            path: "Sources/ArrangeDisplays"
        )
    ]
)
