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
            AssistantSettingsView(controller: controller)
        }
    }
}

private struct AssistantSettingsView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            Section("Inicialização") {
                Toggle(
                    "Iniciar automaticamente ao ligar o Mac",
                    isOn: Binding(
                        get: { controller.launchAtLoginEnabled },
                        set: { controller.setLaunchAtLogin($0) }
                    )
                )
                Text(controller.launchAtLoginStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if controller.launchAtLoginStatus.contains("Aguardando aprovação") {
                    Button("Abrir Itens de Início", action: controller.openLoginItemsSettings)
                }
            }

            Section("Dados locais") {
                Text("As configurações ficam apenas neste Mac. O token do Telegram é armazenado no Keychain.")
                    .foregroundStyle(.secondary)
                Button("Mostrar pasta de dados", action: controller.revealDataFolder)
            }
        }
        .formStyle(.grouped)
        .padding(12)
        .frame(width: 540)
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
