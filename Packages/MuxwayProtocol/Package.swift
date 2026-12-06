// swift-tools-version: 6.0
// Two libraries that import Foundation alone, so they build and test on Linux with the
// open-source toolchain as well as on Apple's platforms:
//   MuxwayProtocol  every rule of the client that is not a pixel, and the calls to a hub;
//   MuxwayClient    the app's one model on top of it: what is listed, what is open, what is sent.
import PackageDescription

let package = Package(
    name: "MuxwayProtocol",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [
        .library(name: "MuxwayProtocol", targets: ["MuxwayProtocol"]),
        .library(name: "MuxwayClient", targets: ["MuxwayClient"]),
    ],
    targets: [
        .target(name: "MuxwayProtocol"),
        .target(name: "MuxwayClient", dependencies: ["MuxwayProtocol"]),
        .testTarget(name: "MuxwayProtocolTests", dependencies: ["MuxwayProtocol"]),
        .testTarget(name: "MuxwayClientTests", dependencies: ["MuxwayClient", "MuxwayProtocol"]),
    ],
    swiftLanguageModes: [.v5]
)
