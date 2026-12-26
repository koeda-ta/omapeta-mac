// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Omapeta",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "OmapetaCore"),
        .executableTarget(name: "Omapeta", dependencies: ["OmapetaCore"]),
        // Command Line Tools には XCTest がないので、テストは実行ファイルにする。
        .executableTarget(name: "OmapetaTests", dependencies: ["OmapetaCore"]),
    ]
)
