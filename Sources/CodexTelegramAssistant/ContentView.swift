import AppKit
import SwiftUI

private enum SidebarDestination: Hashable {
    case overview
    case user(UUID)
}

struct ContentView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var presentationController: AppPresentationController
    @State private var destination: SidebarDestination? = .overview
    @State private var sessionToReset: UUID?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 960, minHeight: 680)
        .background {
            MainWindowObserver(onWindowAvailable: presentationController.observeMainWindow)
                .frame(width: 0, height: 0)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(action: closeToMenuBar) {
                    Label("Fechar", systemImage: "xmark")
                }
                .help("Fechar a janela e manter o assistente na barra de menus")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    controller.addManualUser()
                    if let userID = controller.selectedUserID {
                        destination = .user(userID)
                    }
                } label: {
                    Label("Adicionar usuário", systemImage: "person.badge.plus")
                }
                .help("Adicionar um usuário autorizado")
            }
            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    Button("Mostrar pasta de dados", action: controller.revealDataFolder)
                    Button("Mostrar log", action: controller.revealLog)
                } label: {
                    Label("Arquivos locais", systemImage: "ellipsis.circle")
                }
            }
            ToolbarItem(placement: .status) {
                Label(controller.activity, systemImage: "info.circle")
                    .font(.caption)
                    .lineLimit(1)
                    .help(controller.activity)
            }
        }
        .onChange(of: destination) { _, newDestination in
            if case .user(let userID) = newDestination {
                controller.selectedUserID = userID
            }
        }
        .onChange(of: controller.selectedUserID) { _, userID in
            guard let userID else { return }
            destination = .user(userID)
        }
        .onChange(of: controller.configuration.users.map(\.id)) { _, userIDs in
            if case .user(let selectedID) = destination,
               !userIDs.contains(selectedID) {
                destination = .overview
            }
        }
        .confirmationDialog(
            "Iniciar uma nova sessão?",
            isPresented: Binding(
                get: { sessionToReset != nil },
                set: { if !$0 { sessionToReset = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Nova sessão", role: .destructive) {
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

    private func closeToMenuBar() {
        presentationController.closeMainWindow()
    }

    private var sidebar: some View {
        List(selection: $destination) {
            Label("Visão geral", systemImage: "rectangle.3.group")
                .tag(SidebarDestination.overview)

            Section("Usuários") {
                ForEach(controller.configuration.users) { user in
                    HStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.displayName)
                                .lineLimit(1)
                            Text(user.telegramUserID.isEmpty ? "ID pendente" : user.telegramUserID)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .tag(SidebarDestination.user(user.id))
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Assistente")
        .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 300)
    }

    @ViewBuilder
    private var detail: some View {
        switch destination {
        case .user(let userID):
            if let index = controller.configuration.users.firstIndex(where: { $0.id == userID }) {
                userDetail(index: index)
            } else {
                overview
            }
        case .overview, .none:
            overview
        }
    }

    private var overview: some View {
        page {
            pageHeader(
                title: "Assistente Codex Telegram",
                subtitle: "Controle local do bot, do Codex e das integrações autorizadas.",
                systemImage: "bubble.left.and.exclamationmark.bubble.right"
            ) {
                botStatusBadge
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 180), spacing: AssistantDesignSystem.Spacing.standard)],
                spacing: AssistantDesignSystem.Spacing.standard
            ) {
                AssistantMetric(
                    title: "Telegram",
                    value: controller.botStatus.isRunning ? "Conectado" : "Desconectado",
                    systemImage: "paperplane.fill",
                    color: controller.botStatus.isRunning ? .green : .secondary
                )
                AssistantMetric(
                    title: "Usuários autorizados",
                    value: String(controller.configuration.users.count),
                    systemImage: "person.2.fill",
                    color: .accentColor
                )
                AssistantMetric(
                    title: "Rodando / na fila",
                    value: "\(controller.runningJobs) / \(controller.queuedJobs)",
                    systemImage: "bolt.fill",
                    color: controller.runningJobs > 0 ? .orange : .secondary
                )
                AssistantMetric(
                    title: "Google Calendar",
                    value: controller.googleCalendarEmail.isEmpty ? "Não configurado" : "Conectado",
                    systemImage: "calendar",
                    color: controller.googleCalendarEmail.isEmpty ? .secondary : .green
                )
            }

            telegramConfiguration
            codexConfiguration
            googleCalendarConfiguration
        }
        .navigationTitle("Visão geral")
    }

    private var telegramConfiguration: some View {
        AssistantSection(
            "Telegram",
            subtitle: "O token permanece no Keychain deste Mac. Somente conversas privadas de usuários autorizados são processadas.",
            systemImage: "paperplane"
        ) {
            LabeledContent("Token do bot") {
                HStack {
                    SecureField("Token fornecido pelo BotFather", text: $controller.botToken)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: AssistantDesignSystem.fieldWidth)
                    Button("Salvar", action: controller.saveToken)
                }
            }

            Divider()

            HStack(spacing: AssistantDesignSystem.Spacing.standard) {
                botStatusBadge
                Spacer()
                Link("Abrir BotFather", destination: URL(string: "https://t.me/BotFather")!)
                if controller.botStatus.isRunning {
                    Button("Parar", action: controller.stopBot)
                } else {
                    Button("Iniciar bot", action: controller.startBot)
                        .buttonStyle(.borderedProminent)
                }
            }

            HStack(spacing: AssistantDesignSystem.Spacing.standard) {
                Button(controller.isPairing ? "Código ativo por 60 segundos" : "Gerar código de pareamento") {
                    controller.beginPairing()
                }
                .disabled(!controller.botStatus.isRunning || controller.isPairing)
                Text(controller.pairingCode.isEmpty
                     ? "O usuário envia o código em uma conversa privada."
                     : "Escaneie o QR ou envie /parear \(controller.pairingCode).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            if let pairingURL = controller.pairingURL,
               let qrCode = PairingQRCode.image(for: pairingURL) {
                Divider()

                HStack(alignment: .top, spacing: AssistantDesignSystem.Spacing.section) {
                    Image(nsImage: qrCode)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 168, height: 168)
                        .padding(12)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityLabel("QR code para parear com o bot no Telegram")

                    VStack(alignment: .leading, spacing: AssistantDesignSystem.Spacing.compact) {
                        Text("Parear pelo celular")
                            .font(.headline)
                        Text("Escaneie o QR code, abra a conversa privada no Telegram e toque em Start. O código expira em 60 segundos.")
                            .foregroundStyle(.secondary)
                        Link("Abrir no Telegram", destination: pairingURL)
                        Text("Alternativa: /parear \(controller.pairingCode)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: 420, alignment: .leading)
                }
            }
        }
    }

    private var codexConfiguration: some View {
        AssistantSection(
            "Codex",
            subtitle: "Cada solicitação usa um perfil de permissões gerado para o usuário selecionado.",
            systemImage: "terminal"
        ) {
            LabeledContent("Executável") {
                HStack {
                    TextField("Caminho do Codex CLI", text: $controller.configuration.codexExecutablePath)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: AssistantDesignSystem.fieldWidth)
                    Button("Escolher…", action: controller.chooseCodexExecutable)
                }
            }
            Text(controller.codexStatus)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            Divider()

            LabeledContent("Modelo") {
                HStack {
                    Picker("Modelo", selection: $controller.configuration.model) {
                        Text("Padrão recomendado do Codex").tag("")
                        ForEach(controller.availableModels) { option in
                            Text(option.pickerLabel).tag(option.model)
                        }
                        if !controller.configuration.model.isEmpty,
                           !controller.availableModels.contains(where: { $0.model == controller.configuration.model }) {
                            Text("\(controller.configuration.model) — configuração salva")
                                .tag(controller.configuration.model)
                        }
                    }
                    .labelsHidden()
                    .frame(width: AssistantDesignSystem.fieldWidth)
                    Button(action: controller.refreshModels) {
                        if controller.isRefreshingModels {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(controller.isRefreshingModels)
                    .help("Atualizar modelos disponíveis")
                }
            }
            Text(controller.modelCatalogStatus)
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            LabeledContent("Comportamento") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Permitir pesquisa web nativa", isOn: $controller.configuration.enableWebSearch)
                    Toggle("Iniciar bot ao abrir", isOn: $controller.configuration.autoStartBotOnLaunch)
                    Toggle("Descartar mensagens recebidas enquanto estava parado", isOn: $controller.configuration.discardPendingMessagesOnStart)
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
                    Stepper(
                        "Limite de anexos: \(controller.configuration.maximumAttachmentMegabytes) MB",
                        value: $controller.configuration.maximumAttachmentMegabytes,
                        in: 1...50
                    )
                }
                .frame(maxWidth: AssistantDesignSystem.fieldWidth, alignment: .leading)
            }
        }
    }

    private var googleCalendarConfiguration: some View {
        AssistantSection(
            "Google Calendar",
            subtitle: "A service account só acessa calendários compartilhados explicitamente e a permissão é verificada antes do uso.",
            systemImage: "calendar"
        ) {
            HStack {
                Image(systemName: controller.googleCalendarEmail.isEmpty
                      ? "calendar.badge.exclamationmark"
                      : "calendar.badge.checkmark")
                    .foregroundStyle(
                        controller.googleCalendarEmail.isEmpty
                            ? Color(nsColor: .secondaryLabelColor)
                            : Color.green
                    )
                Text(controller.googleCalendarStatus)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Link(
                    "Abrir configurações do Calendar",
                    destination: URL(string: "https://calendar.google.com/calendar/u/0/r/settings")!
                )
            }
            if !controller.googleCalendarEmail.isEmpty {
                Divider()
                LabeledContent("E-mail de compartilhamento") {
                    HStack {
                        Text(controller.googleCalendarEmail)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                        Button("Copiar", action: controller.copyGoogleCalendarEmail)
                    }
                }
            }
        }
    }

    private func userDetail(index: Int) -> some View {
        let userID = controller.configuration.users[index].id
        let displayName = controller.configuration.users[index].displayName

        return page {
            pageHeader(
                title: displayName,
                subtitle: "Permissões e integrações deste usuário do Telegram.",
                systemImage: "person.crop.circle.fill"
            ) {
                if controller.configuration.users[index].parsedTelegramUserID == nil {
                    AssistantStatusBadge(title: "ID pendente", systemImage: "exclamationmark.triangle.fill", color: .orange)
                } else {
                    AssistantStatusBadge(title: "Autorizado", systemImage: "checkmark.shield.fill", color: .green)
                }
            }

            AssistantSection(
                "Identidade e sessão",
                subtitle: "O ID numérico é a identidade usada para autorizar mensagens privadas.",
                systemImage: "person.text.rectangle"
            ) {
                LabeledContent("Nome") {
                    TextField("Nome", text: $controller.configuration.users[index].displayName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: AssistantDesignSystem.fieldWidth)
                }
                LabeledContent("Telegram user_id") {
                    TextField("ID numérico", text: $controller.configuration.users[index].telegramUserID)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: AssistantDesignSystem.fieldWidth)
                }
                LabeledContent("Respostas") {
                    Toggle("Também responder em áudio", isOn: $controller.configuration.users[index].replyWithVoice)
                        .frame(width: AssistantDesignSystem.fieldWidth, alignment: .leading)
                }
                Divider()
                HStack {
                    Label(
                        controller.sessionTurnCount(for: userID) == 0
                            ? "Nenhuma sessão ativa"
                            : "Sessão ativa · \(controller.sessionTurnCount(for: userID)) interações",
                        systemImage: "bubble.left.and.bubble.right"
                    )
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button("Nova sessão", role: .destructive) {
                        sessionToReset = userID
                    }
                    .disabled(controller.sessionTurnCount(for: userID) == 0)
                }
            }

            calendarPermissions(index: index, userID: userID)
            folderPermissions(index: index, userID: userID)

            HStack {
                Spacer()
                Button("Remover usuário…", role: .destructive) {
                    controller.removeSelectedUser()
                    destination = .overview
                }
            }
        }
        .navigationTitle(displayName)
    }

    private func calendarPermissions(index: Int, userID: UUID) -> some View {
        AssistantSection(
            "Calendários autorizados",
            subtitle: "O acesso configurado aqui nunca amplia a permissão concedida no próprio Google Calendar.",
            systemImage: "calendar.badge.checkmark"
        ) {
            HStack {
                Text("\(controller.configuration.users[index].calendarGrants.count) calendários")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Adicionar calendário", systemImage: "plus") {
                    controller.addCalendar(to: userID)
                }
                .disabled(controller.googleCalendarEmail.isEmpty)
            }

            if controller.configuration.users[index].calendarGrants.isEmpty {
                ContentUnavailableView(
                    "Nenhum calendário",
                    systemImage: "calendar.badge.plus",
                    description: Text("Compartilhe um calendário com a service account e adicione o ID aqui.")
                )
                .frame(maxWidth: .infinity, minHeight: 150)
            } else {
                ForEach($controller.configuration.users[index].calendarGrants) { $grant in
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Nome", text: $grant.displayName)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: AssistantDesignSystem.compactFieldWidth)
                            TextField("ID do calendário", text: $grant.calendarID)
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
                                controller.configuration.users[index].calendarGrants.removeAll { $0.id == grant.id }
                                controller.calendarVerification.removeValue(forKey: grant.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .help("Remover calendário")
                        }
                        Label(
                            controller.calendarVerification[grant.id] ?? "Ainda não verificado nesta sessão.",
                            systemImage: "info.circle"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func folderPermissions(index: Int, userID: UUID) -> some View {
        AssistantSection(
            "Pastas autorizadas",
            subtitle: "Somente leitura permite consultar e listar. Leitura e escrita também permite criar, alterar, mover e apagar dentro da pasta. O restante do disco é negado.",
            systemImage: "folder.badge.gearshape"
        ) {
            HStack {
                Text("\(controller.configuration.users[index].folderGrants.count) pastas")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Adicionar pasta…", systemImage: "plus") {
                    chooseFolder(for: userID)
                }
            }

            if controller.configuration.users[index].folderGrants.isEmpty {
                folderDropZone(userID: userID, compact: false)
            } else {
                ForEach($controller.configuration.users[index].folderGrants) { $grant in
                    Divider()
                    HStack(spacing: 10) {
                        Image(systemName: grant.access == .read ? "eye" : "pencil.and.outline")
                            .foregroundStyle(grant.access == .read ? .blue : .orange)
                            .frame(width: 24)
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
                            controller.configuration.users[index].folderGrants.removeAll { $0.id == grant.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .help("Remover pasta")
                    }
                }
                folderDropZone(userID: userID, compact: true)
            }
        }
    }

    private func folderDropZone(userID: UUID, compact: Bool) -> some View {
        RoundedRectangle(cornerRadius: AssistantDesignSystem.cornerRadius)
            .strokeBorder(.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [6]))
            .background(.secondary.opacity(0.04), in: RoundedRectangle(cornerRadius: AssistantDesignSystem.cornerRadius))
            .frame(height: compact ? 54 : 110)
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

    private var botStatusBadge: AssistantStatusBadge {
        switch controller.botStatus {
        case .running:
            return AssistantStatusBadge(title: controller.botStatus.label, systemImage: "checkmark.circle.fill", color: .green)
        case .starting:
            return AssistantStatusBadge(title: controller.botStatus.label, systemImage: "clock.fill", color: .orange)
        case .error:
            return AssistantStatusBadge(title: controller.botStatus.label, systemImage: "exclamationmark.triangle.fill", color: .red)
        case .stopped:
            return AssistantStatusBadge(title: controller.botStatus.label, systemImage: "pause.circle.fill", color: .secondary)
        }
    }

    private func page<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AssistantDesignSystem.Spacing.section) {
                content()
            }
            .frame(maxWidth: AssistantDesignSystem.contentMaxWidth, alignment: .leading)
            .padding(AssistantDesignSystem.Spacing.page)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func pageHeader<Accessory: View>(
        title: String,
        subtitle: String,
        systemImage: String,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 28))
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.title2.bold())
                Text(subtitle)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            accessory()
        }
        .accessibilityElement(children: .contain)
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
