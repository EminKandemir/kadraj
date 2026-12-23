// swift-tools-version: 5.9
import PackageDescription

// The whole camera screen as a library, so it can be the root of the Kadraj app
// and also one section of a larger app (it is embedded in the Tarayici app).
// iOS 27: the scene reading uses the on-device model's image input.
let package = Package(
    name: "KadrajUI",
    platforms: [.iOS("27.0")],
    products: [
        .library(name: "KadrajUI", targets: ["KadrajUI"])
    ],
    dependencies: [
        .package(path: "../CoachCore")
    ],
    targets: [
        .target(name: "KadrajUI", dependencies: [.product(name: "CoachCore", package: "CoachCore")])
    ]
)
