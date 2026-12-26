// swift-tools-version:5.9
import PackageDescription

// Everything that can be tested without a phone. No UI, no Apple-only frameworks, so it also builds on Linux.
let package = Package(
    name: "PoloDriveKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "TripCore", targets: ["TripCore"])],
    targets: [
        .target(name: "TripCore"),
        .testTarget(name: "TripCoreTests", dependencies: ["TripCore"], resources: [.copy("Fixtures")]),
    ]
)
