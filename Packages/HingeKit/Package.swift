// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HingeKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "HingeProtocol", targets: ["HingeProtocol"]),
        .library(name: "HingeTransport", targets: ["HingeTransport"]),
        .library(name: "HingeCrypto", targets: ["HingeCrypto"]),
        .library(name: "HingeVideo", targets: ["HingeVideo"]),
    ],
    targets: [
        .target(name: "HingeProtocol", path: "Sources/Protocol"),
        .target(name: "HingeTransport", dependencies: ["HingeProtocol", "HingeCrypto"], path: "Sources/Transport"),
        .target(name: "HingeCrypto", path: "Sources/Crypto"),
        .target(name: "HingeVideo", dependencies: ["HingeProtocol"], path: "Sources/Video"),
        .testTarget(name: "HingeVideoTests", dependencies: ["HingeVideo"], path: "Tests/VideoTests"),
    ]
)
