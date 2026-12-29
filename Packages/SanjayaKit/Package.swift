// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SanjayaKit",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "SanjayaProtocol", targets: ["SanjayaProtocol"]),
        .library(name: "SanjayaTransport", targets: ["SanjayaTransport"]),
        .library(name: "SanjayaCrypto", targets: ["SanjayaCrypto"]),
        .library(name: "SanjayaInput", targets: ["SanjayaInput"]),
        .library(name: "SanjayaVideo", targets: ["SanjayaVideo"]),
    ],
    targets: [
        .target(name: "SanjayaProtocol", path: "Sources/Protocol"),
        .target(name: "SanjayaTransport", dependencies: ["SanjayaProtocol", "SanjayaCrypto"], path: "Sources/Transport"),
        .target(name: "SanjayaCrypto", path: "Sources/Crypto"),
        .target(name: "SanjayaInput", dependencies: ["SanjayaProtocol"], path: "Sources/Input"),
        .target(name: "SanjayaVideo", dependencies: ["SanjayaProtocol"], path: "Sources/Video"),
        .testTarget(name: "SanjayaProtocolTests", dependencies: ["SanjayaProtocol"], path: "Tests/ProtocolTests"),
        .testTarget(name: "SanjayaInputTests", dependencies: ["SanjayaInput"], path: "Tests/InputTests"),
        .testTarget(name: "SanjayaTransportTests", dependencies: ["SanjayaTransport"], path: "Tests/TransportTests"),
        .testTarget(
            name: "SanjayaVideoTests", dependencies: ["SanjayaProtocol", "SanjayaVideo"], path: "Tests/VideoTests",
            resources: [.copy("Recorded")]),
    ]
)
