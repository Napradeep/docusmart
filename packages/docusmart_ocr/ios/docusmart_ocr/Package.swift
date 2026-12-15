// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "docusmart_ocr",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "docusmart-ocr", targets: ["docusmart_ocr"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        // Tesseract 4.1 for iOS (MIT). Archived upstream but stable; the only
        // maintained-enough free option for Tamil OCR on iOS.
        .package(url: "https://github.com/SwiftyTesseract/SwiftyTesseract.git", exact: "4.0.1"),
    ],
    targets: [
        .target(
            name: "docusmart_ocr",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "SwiftyTesseract", package: "SwiftyTesseract"),
            ]
        )
    ]
)
