// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "IrelandCapitalGainsTaxCalculator",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "IrelandCGTCalculator", targets: ["CGTCalculatorApp"]),
        .executable(name: "ie-cgt", targets: ["ie-cgt"]),
        .library(name: "CGTEngine", targets: ["CGTEngine"]),
    ],
    targets: [
        // Calculation engine: importing, FIFO matching, annual tax, FX, storage, export. No UI.
        .target(name: "CGTEngine"),
        // SwiftUI macOS app.
        .executableTarget(name: "CGTCalculatorApp", dependencies: ["CGTEngine"]),
        // Command-line report tool.
        .executableTarget(name: "ie-cgt", dependencies: ["CGTEngine"]),
        // Engine self-tests (XCTest isn't available with Command Line Tools only).
        .executableTarget(name: "cgt-selftest", dependencies: ["CGTEngine"], path: "Tests/SelfTest"),
    ]
)
