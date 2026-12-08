// swift-tools-version:5.3
import PackageDescription

let package = Package(
    name: "linkus-sdk",
    platforms: [.iOS(.v11), .macOS(.v10_13)],
    products: [
        .library(name: "linkus-sdk", targets: ["linkus_sdk_iOS"]),
        .library(name: "linkus-sdk-MacOS", targets: ["linkus_sdk_MacOS"]),
    ],
    targets: [
        .binaryTarget(name: "linkus_sdk_iOS",
            url: "https://github.com/Yeastar-PBX/linkus-iOS-MacOS-sdk/releases/download/spm-test-1/linkus_sdk_iOS.xcframework.zip",
            checksum: "293eed893a21eab5f746d17b315af1cdc11e392c3433b9dd9a94946934108b1b"),
        .binaryTarget(name: "linkus_sdk_MacOS",
            url: "https://github.com/Yeastar-PBX/linkus-iOS-MacOS-sdk/releases/download/spm-test-1/linkus_sdk_MacOS.xcframework.zip",
            checksum: "90d91d4107417166cbddc1e6239fed83e43a220e26c4e78fb4a70e999d2eb1ff"),
    ]
)
