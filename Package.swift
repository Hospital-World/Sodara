// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "Sodara",
    platforms: [.macOS("14.4")],
    targets: [
        .executableTarget(name: "Sodara", path: ".", exclude: ["scripts","resources","packages/OCREngine","packages/VLEngine","Tests","docs","README.md","CHANGELOG.md","LICENSE"],
            sources: ["apps/sodara-macos","packages/SodaraUI","packages/DocumentCore","packages/ModelManager","packages/ExportKit"],
            linkerSettings: [.linkedLibrary("z")]),
        .testTarget(name: "SodaraTests", dependencies: ["Sodara"], path:"Tests")
    ]
)
