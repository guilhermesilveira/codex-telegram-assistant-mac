// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "CodexTelegramAssistant",
    platforms: [.macOS(.v14)],
    products: [
        .executable(
            name: "CodexTelegramAssistant",
            targets: ["CodexTelegramAssistant"]
        )
    ],
    targets: [
        .executableTarget(
            name: "CodexTelegramAssistant",
            path: "Sources/CodexTelegramAssistant"
        ),
        .testTarget(
            name: "CodexTelegramAssistantTests",
            dependencies: ["CodexTelegramAssistant"],
            path: "Tests/CodexTelegramAssistantTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
