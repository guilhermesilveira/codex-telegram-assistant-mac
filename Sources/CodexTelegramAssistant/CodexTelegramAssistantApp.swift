import SwiftUI

@main
struct CodexTelegramAssistantApp: App {
    @StateObject private var controller = AppController()

    var body: some Scene {
        WindowGroup {
            ContentView(controller: controller)
                .task {
                    controller.refreshModels()
                    controller.refreshConversationCounts()
                    controller.refreshGoogleCalendarStatus()
                    controller.loadTokenAndAutoStart()
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1_080, height: 760)

        Settings {
            VStack(alignment: .leading, spacing: 14) {
                Text("Assistente Codex Telegram")
                    .font(.title2.bold())
                Text("As configurações ficam apenas neste Mac. O token do Telegram é armazenado no Keychain.")
                    .foregroundStyle(.secondary)
                Button("Mostrar pasta de dados", action: controller.revealDataFolder)
            }
            .padding(24)
            .frame(width: 520)
        }
    }
}
