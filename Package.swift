// swift-tools-version: 6.0
// Dùng cho xtool (build iOS trên Linux/WSL). GitHub Actions vẫn dùng project.yml (XcodeGen).
import PackageDescription

let package = Package(
    name: "HomeSigner",
    platforms: [.iOS(.v17)],
    products: [.library(name: "HomeSigner", targets: ["HomeSigner"])],
    targets: [
        .target(name: "HomeSigner", path: "Sources")
    ],
    swiftLanguageModes: [.v5]
)
