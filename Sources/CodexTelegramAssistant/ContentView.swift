import AppKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var controller: AppController
    @State private var sessionToReset: UUID?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    botConfiguration
                    codexConfiguration
                    googleCalendarConfiguration
                    if let index = selectedUserIndex {
                        userEditor(index: index)
                    } else {
                        ContentUnavailableView(
                            "Nenhum usuário",
                            systemImage: "person.crop.circle.badge.plus",
                            description: Text("Adicione manualmente ou use o pareamento pelo Telegram.")
                        )
                        .frame(maxWidth: .infinity, minHeight: 260)
                    }
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                statusBar
            }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 980, minHeight: 680)
        .confirmationDialog(
            "Iniciar uma nova sessão?",
            isPresented: Binding(
                get: { sessionToReset != nil },
                set: { if !$0 { sessionToReset = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("NOVA SESSÃO", role: .destructive) {
                if let sessionToReset {
                    controller.startNewSession(for: sessionToReset)
                }
                sessionToReset = nil
            }
            Button("Cancelar", role: .cancel) {
                sessionToReset = nil
            }
        } message: {
            Text("A próxima mensagem começará outra sessão do Codex. A sessão anterior continuará armazenada localmente, mas não será retomada pelo bot.")
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $controller.selectedUserID) {
                Section("Usuários autorizados") {
                    ForEach(controller.configuration.users) { user in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(user.displayName)
                                .fontWeight(.medium)
                            Text(user.telegramUserID.isEmpty ? "ID não informado" : user.telegramUserID)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        .tag(user.id)
                    }
                }
            }
            HStack {
                Button(action: controller.addManualUser) {
                    Image(systemName: "plus")
                }
                .help("Adicionar usuário manualmente")
                Button(action: controller.removeSelectedUser) {
                    Image(systemName: "minus")
                }
                .disabled(controller.selectedUserID == nil)
                .help("Remover usuário")
                Spacer()
            }
            .buttonStyle(.borderless)
            .padding(10)
        }
        .navigationTitle("Assistente")
    }

    private var botConfiguration: some View {
        GroupBox("Telegram") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SecureField("Token fornecido pelo BotFather", text: $controller.botToken)
                        .textFieldStyle(.roundedBorder)
                    Button("Salvar no Keychain", action: controller.saveToken)
                }
                HStack(spacing: 10) {
                    Circle()
                        .fill(controller.botStatus.isRunning ? .green : .secondary)
                        .frame(width: 10, height: 10)
                    Text(controller.botStatus.label)
                    Spacer()
                    Link("Abrir BotFather", destination: URL(string: "https://t.me/BotFather")!)
                    if controller.botStatus.isRunning {
                        Button("Parar", action: controller.stopBot)
                            .buttonStyle(.bordered)
                    } else {
                        Button("Iniciar bot", action: controller.startBot)
                            .buttonStyle(.borderedProminent)
                    }
                }
                HStack {
                    Button(controller.isPairing ? "Código ativo por 60s" : "Gerar código de pareamento") {
                        controller.beginPairing()
                    }
                    .disabled(!controller.botStatus.isRunning || controller.isPairing)
                    Text(controller.pairingCode.isEmpty
                         ? "O usuário deverá enviar o código ao bot em conversa privada."
                         : "Envie /parear \(controller.pairingCode) ao bot.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                HStack(spacing: 16) {
                    if controller.runningJobs > 0 {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Label(
                        "\(controller.runningJobs) rodando",
                        systemImage: "bolt.fill"
                    )
                    Label(
                        "\(controller.queuedJobs) na fila",
                        systemImage: "tray.full"
                    )
                    Spacer()
                }
            }
            .padding(8)
        }
    }

    private var codexConfiguration: some View {
        GroupBox("Codex e execução") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Caminho do Codex CLI", text: $controller.configuration.codexExecutablePath)
                        .textFieldStyle(.roundedBorder)
                    Button("Escolher…", action: controller.chooseCodexExecutable)
                }
                Text(controller.codexStatus)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                HStack(spacing: 18) {
                    Toggle("Permitir pesquisa web nativa", isOn: $controller.configuration.enableWebSearch)
                    Toggle("Iniciar bot ao abrir", isOn: $controller.configuration.autoStartBotOnLaunch)
                    Toggle(
                        "Descartar mensagens recebidas enquanto estava parado",
                        isOn: $controller.configuration.discardPendingMessagesOnStart
                    )
                }
                HStack {
                    Text("Modelo")
                    Picker("Modelo", selection: $controller.configuration.model) {
                        Text("Padrão recomendado do Codex").tag("")
                        ForEach(controller.availableModels) { option in
                            Text(option.pickerLabel).tag(option.model)
                        }
                        if !controller.configuration.model.isEmpty,
                           !controller.availableModels.contains(where: {
                               $0.model == controller.configuration.model
                           }) {
                            Text("\(controller.configuration.model) — configuração salva")
                                .tag(controller.configuration.model)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 290)
                    Button(action: controller.refreshModels) {
                        if controller.isRefreshingModels {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(controller.isRefreshingModels)
                    .help("Atualizar modelos disponíveis")
                    Stepper(
                        "Anexos: \(controller.configuration.maximumAttachmentMegabytes) MB",
                        value: $controller.configuration.maximumAttachmentMegabytes,
                        in: 1...50
                    )
                    Spacer()
                    Toggle(
                        "Abrir no login",
                        isOn: Binding(
                            get: { controller.launchAtLoginEnabled },
                            set: { controller.setLaunchAtLogin($0) }
                        )
                    )
                }
                Text(controller.modelCatalogStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
        }
    }

    private var googleCalendarConfiguration: some View {
        GroupBox("Google Calendar") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: controller.googleCalendarEmail.isEmpty
                        ? "calendar.badge.exclamationmark"
                        : "calendar.badge.checkmark")
                    Text(controller.googleCalendarStatus)
                    Spacer()
                    Link(
                        "Abrir configurações do Calendar",
                        destination: URL(string: "https://calendar.google.com/calendar/u/0/r/settings")!
                    )
                }
                if !controller.googleCalendarEmail.isEmpty {
                    HStack {
                        Text(controller.googleCalendarEmail)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                        Button("Copiar e-mail", action: controller.copyGoogleCalendarEmail)
                    }
                    Text("Compartilhe somente os calendários desejados com esse e-mail. A permissão concedida pelo Google é verificada antes de o calendário ser usado.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        }
    }

    @ViewBuilder
    private func userEditor(index: Int) -> some View {
        let userID = controller.configuration.users[index].id
        GroupBox("Permissões de \(controller.configuration.users[index].displayName)") {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    TextField(
                        "Nome",
                        text: $controller.configuration.users[index].displayName
                    )
                    .textFieldStyle(.roundedBorder)
                    TextField(
                        "Telegram user_id numérico",
                        text: $controller.configuration.users[index].telegramUserID
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 230)
                    Toggle(
                        "Também responder em áudio",
                        isOn: $controller.configuration.users[index].replyWithVoice
                    )
                }

                HStack {
                    Label(
                        controller.sessionTurnCount(for: userID) == 0
                            ? "Nenhuma sessão ativa"
                            : "Sessão Codex ativa — \(controller.sessionTurnCount(for: userID)) interações",
                        systemImage: "bubble.left.and.bubble.right"
                    )
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button("Nova sessão", role: .destructive) {
                        sessionToReset = userID
                    }
                    .disabled(controller.sessionTurnCount(for: userID) == 0)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Calendários autorizados")
                            .font(.headline)
                        Spacer()
                        Button("Adicionar calendário") {
                            controller.addCalendar(to: userID)
                        }
                        .disabled(controller.googleCalendarEmail.isEmpty)
                    }
                    if controller.configuration.users[index].calendarGrants.isEmpty {
                        Text("Nenhum calendário liberado para este usuário do Telegram.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach($controller.configuration.users[index].calendarGrants) { $grant in
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    TextField("Nome", text: $grant.displayName)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 180)
                                    TextField("ID do calendário (geralmente o e-mail)", text: $grant.calendarID)
                                        .textFieldStyle(.roundedBorder)
                                    Picker("Acesso", selection: $grant.access) {
                                        ForEach(CalendarAccess.allCases) { access in
                                            Text(access.title).tag(access)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 175)
                                    Button("Verificar") {
                                        controller.verifyCalendar(grantID: grant.id, for: userID)
                                    }
                                    .disabled(grant.calendarID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    Button(role: .destructive) {
                                        controller.configuration.users[index].calendarGrants.removeAll {
                                            $0.id == grant.id
                                        }
                                        controller.calendarVerification.removeValue(forKey: grant.id)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                Text(controller.calendarVerification[grant.id] ?? "Ainda não verificado nesta sessão.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(10)
                            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }

                HStack {
                    Text("Pastas autorizadas")
                        .font(.headline)
                    Spacer()
                    Button("Adicionar pasta…") {
                        chooseFolder(for: userID)
                    }
                }

                if controller.configuration.users[index].folderGrants.isEmpty {
                    folderDropZone(userID: userID, compact: false)
                } else {
                    VStack(spacing: 8) {
                        ForEach($controller.configuration.users[index].folderGrants) { $grant in
                            HStack(spacing: 10) {
                                Image(systemName: grant.access == .read ? "eye" : "pencil.and.outline")
                                    .foregroundStyle(grant.access == .read ? .blue : .orange)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(grant.displayName)
                                        .fontWeight(.medium)
                                    Text(grant.path)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                Picker("Acesso", selection: $grant.access) {
                                    ForEach(FolderAccess.allCases) { access in
                                        Text(access.title).tag(access)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 180)
                                Button(role: .destructive) {
                                    controller.configuration.users[index].folderGrants.removeAll {
                                        $0.id == grant.id
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(10)
                            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                    folderDropZone(userID: userID, compact: true)
                }

                Text("Somente leitura permite consultar e listar. Leitura e escrita também permite criar, alterar, mover e apagar dentro da pasta. O restante do disco é negado pelo perfil do Codex.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
        }
    }

    private func folderDropZone(userID: UUID, compact: Bool) -> some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [6]))
            .background(.secondary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            .frame(height: compact ? 48 : 90)
            .overlay {
                Label(
                    compact ? "Arraste outra pasta" : "Arraste pastas para cá — entram como somente leitura",
                    systemImage: "folder.badge.plus"
                )
                .foregroundStyle(.secondary)
            }
            .dropDestination(for: URL.self) { urls, _ in
                let folders = urls.filter(\.hasDirectoryPath)
                folders.forEach { controller.addFolder($0, to: userID) }
                return !folders.isEmpty
            }
    }

    private var statusBar: some View {
        HStack {
            Image(systemName: "info.circle")
            Text(controller.activity)
                .lineLimit(2)
            Spacer()
            Button("Dados…", action: controller.revealDataFolder)
                .buttonStyle(.borderless)
            Button("Log…", action: controller.revealLog)
                .buttonStyle(.borderless)
        }
        .font(.caption)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var selectedUserIndex: Int? {
        guard let id = controller.selectedUserID else { return nil }
        return controller.configuration.users.firstIndex { $0.id == id }
    }

    private func chooseFolder(for userID: UUID) {
        let panel = NSOpenPanel()
        panel.title = "Selecione uma pasta"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            panel.urls.forEach { controller.addFolder($0, to: userID) }
        }
    }
}
