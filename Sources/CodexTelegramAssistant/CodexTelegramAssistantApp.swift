import AppKit
import SwiftUI

@main
struct CodexTelegramAssistantApp: App {
    @StateObject private var controller = AppController()
    @StateObject private var presentationController = AppPresentationController()

    var body: some Scene {
        Window("Assistente Codex Telegram", id: "main") {
            ContentView(
                controller: controller,
                presentationController: presentationController
            )
                .task {
                    controller.initializeIfNeeded()
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1_080, height: 760)

        MenuBarExtra("Assistente Codex Telegram", systemImage: "paperplane.circle.fill") {
            AssistantMenuBarView(
                controller: controller,
                presentationController: presentationController
            )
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
    @ObservedObject var presentationController: AppPresentationController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(controller.botStatus.label)

        Button("Abrir painel") {
            presentationController.openMainWindow {
                openWindow(id: "main")
            }
        }
        .keyboardShortcut("o")

        Divider()

        Button("Encerrar Assistente") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
