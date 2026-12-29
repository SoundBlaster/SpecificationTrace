// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "SpecificationTrace",
    platforms: [.macOS(.v10_15), .iOS(.v13), .watchOS(.v6), .tvOS(.v13)],
    products: [.library(name: "SpecificationTrace", targets: ["SpecificationTrace"])],
    targets: [
        .target(name: "SpecificationTrace"),
        .testTarget(name: "SpecificationTraceTests", dependencies: ["SpecificationTrace"]),
    ]
)
