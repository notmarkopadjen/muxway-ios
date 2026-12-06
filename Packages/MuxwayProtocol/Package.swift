// swift-tools-version: 6.0
// MuxwayProtocol: every rule of the client that is not a pixel. Foundation only, so it builds
// and tests on Linux with the open-source toolchain as well as on Apple's platforms.
import PackageDescription

let package = Package(
    name: "MuxwayProtocol",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [.library(name: "MuxwayProtocol", targets: ["MuxwayProtocol"])],
    targets: [
        .target(name: "MuxwayProtocol"),
        .testTarget(name: "MuxwayProtocolTests", dependencies: ["MuxwayProtocol"]),
    ],
    swiftLanguageModes: [.v5]
)
