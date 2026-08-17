import AppKit
import SwiftUI

@main
struct CodexTelegramAssistantApp: App {
    @StateObject private var controller = AppController()

    var body: some Scene {
        Window("Assistente Codex Telegram", id: "main") {
            ContentView(controller: controller)
                .task {
                    controller.initializeIfNeeded()
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1_080, height: 760)

        MenuBarExtra("Assistente Codex Telegram", systemImage: "paperplane.circle.fill") {
            AssistantMenuBarView(controller: controller)
        }
        .menuBarExtraStyle(.menu)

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

private struct AssistantMenuBarView: View {
    @ObservedObject var controller: AppController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(controller.botStatus.label)

        Button("Abrir painel") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut("o")

        Divider()

        Button("Encerrar Assistente") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
