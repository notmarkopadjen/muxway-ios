// swift-tools-version: 6.0
// MuxwayShared: what the app, the watch app and the extensions share and Linux cannot build:
// the Keychain vault, the settings, the notification categories, the watch link's two ends.
import PackageDescription

let package = Package(
    name: "MuxwayShared",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [.library(name: "MuxwayShared", targets: ["MuxwayShared"])],
    dependencies: [.package(path: "../MuxwayProtocol")],
    targets: [
        // Its tests need a Keychain, so they are the app's own (App/MuxwayTests), on a simulator.
        .target(name: "MuxwayShared", dependencies: ["MuxwayProtocol"]),
    ],
    swiftLanguageModes: [.v5]
)
