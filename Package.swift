// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "QuadCastRGB",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "qcrgb", targets: ["qcrgb"]),
        .executable(name: "QuadCastLight", targets: ["QuadCastLight"]),
    ],
    targets: [
        .target(name: "QuadCastCore", linkerSettings: [.linkedFramework("IOKit")]),
        .executableTarget(name: "qcrgb", dependencies: ["QuadCastCore"]),
        .executableTarget(name: "QuadCastLight", dependencies: ["QuadCastCore"]),
    ]
)
