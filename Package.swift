// swift-tools-version: 5.9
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
    ]
)
