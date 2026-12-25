// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "CardScanner",
    defaultLocalization: "en",
    // macOS is here only so that the tests run without a simulator.
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "CardScanner", targets: ["CardScanner"])],
    targets: [
        .target(name: "CardScannerCore", resources: [.copy("Resources/raised-digits.bin")]),
        .target(name: "CardScanner", dependencies: ["CardScannerCore"], resources: [.process("Resources")]),
        .testTarget(name: "CardScannerCoreTests", dependencies: ["CardScannerCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "CardScannerTests", dependencies: ["CardScanner"]),
    ]
)
