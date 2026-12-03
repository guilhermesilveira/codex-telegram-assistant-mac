import AppKit
import Foundation
import ServiceManagement

@MainActor
final class AppController: ObservableObject {
    @Published var configuration: AppConfiguration {
        didSet { persistConfiguration() }
    }
    @Published var botToken: String
    @Published var botStatus: BotStatus = .stopped
    @Published var activity = "Pronto para configurar."
    @Published var selectedUserID: UUID?
    @Published var isPairing = false
    @Published var pairingCode = ""
    @Published private(set) var launchAtLoginEnabled: Bool
    @Published private(set) var launchAtLoginStatus = "Verificando item de início…"
    @Published var availableModels: [CodexModelOption] = []
    @Published var modelCatalogStatus = "Modelos ainda não consultados."
    @Published var isRefreshingModels = false
    @Published var runningJobs = 0
    @Published var queuedJobs = 0
    @Published var sessionTurnCounts: [String: Int] = [:]
    @Published var googleCalendarEmail = ""
    @Published var googleCalendarStatus = "Verificando credencial…"
    @Published var calendarVerification: [UUID: String] = [:]

    let paths: AppPaths
    private let configurationStore: ConfigurationStore
    private let keychainStore: KeychainStore
    private let logger: EventLogger
    private let runner: CodexRunner
    private let modelCatalog: CodexModelCatalog
    private let sessionStore: CodexSessionStore
    private let googleCalendar: GoogleCalendarService
    private let service: TelegramBotService
    private var isInitializing = true
    private var didInitialize = false
    private var pairingResetTask: Task<Void, Never>?

    init() {
        let paths = AppPaths()
        self.paths = paths
        let logger = EventLogger(fileURL: paths.logFile)
        self.logger = logger
        configurationStore = ConfigurationStore(paths: paths)
        keychainStore = KeychainStore()
        runner = CodexRunner(paths: paths, logger: logger)
        modelCatalog = CodexModelCatalog(runner: runner)
        sessionStore = CodexSessionStore(paths: paths)
        googleCalendar = GoogleCalendarService(
            credentialURL: paths.googleCalendarCredentialFile
        )
        service = TelegramBotService(
            paths: paths,
            runner: runner,
            transcriber: SpeechTranscriber(),
            voiceRenderer: VoiceRenderer(),
            logger: logger,
            sessionStore: sessionStore,
            googleCalendar: googleCalendar
        )
        configuration = (try? configurationStore.load()) ?? .empty
        botToken = ""
        launchAtLoginEnabled = LaunchAtLoginPreference.isEnabled()
        selectedUserID = configuration.users.first?.id
        isInitializing = false
        logger.log("Aplicativo aberto.")

        if let detected = runner.discoverExecutable(
            configuredPath: configuration.codexExecutablePath
        ), detected != configuration.codexExecutablePath {
            configuration.codexExecutablePath = detected
        }
    }

    var codexStatus: String {
        guard let executable = runner.discoverExecutable(
            configuredPath: configuration.codexExecutablePath
        ) else {
            return "Codex CLI não encontrado"
        }
        let auth = runner.verifyAuthentication() ? "login encontrado" : "login ausente"
        return "\(executable) — \(auth)"
    }

    var pairingURL: URL? {
        guard !pairingCode.isEmpty,
              case .running(let username) = botStatus else { return nil }
        return PairingDeepLink.makeURL(botUsername: username, code: pairingCode)
    }

    func initializeIfNeeded() {
        guard !didInitialize else { return }
        didInitialize = true
        synchronizeLaunchAtLogin()
        refreshModels()
        refreshSessionCounts()
        refreshGoogleCalendarStatus()
        loadTokenAndAutoStart()
    }

    func saveToken() {
        do {
            try keychainStore.saveToken(botToken)
            activity = botToken.isEmpty
                ? "Token removido do Keychain."
                : "Token salvo com segurança no Keychain."
        } catch {
            activity = error.localizedDescription
        }
    }

    func startBot() {
        guard !botStatus.isRunning else { return }
        guard !botToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            botStatus = .error("Informe o token criado pelo BotFather.")
            return
        }
        botStatus = .starting
        activity = "Validando o bot no Telegram…"
        Task {
            do {
                let identity = try await service.start(
                    token: botToken,
                    configurationProvider: { [weak self] in
                        self?.configuration ?? .empty
                    },
                    pairingHandler: { [weak self] telegramID, name in
                        self?.completePairing(telegramID: telegramID, name: name)
                    },
                    statusHandler: { [weak self] message in
                        self?.activity = message
                    },
                    queueStatusHandler: { [weak self] running, queued in
                        self?.runningJobs = running
                        self?.queuedJobs = queued
                    },
                    sessionChangedHandler: { [weak self] telegramID, count in
                        self?.sessionTurnCounts[telegramID] = count
                    }
                )
                botStatus = .running(username: identity.username)
                activity = "Bot conectado e aguardando mensagens privadas."
            } catch {
                botStatus = .error(error.localizedDescription)
                activity = error.localizedDescription
            }
        }
    }

    func autoStartIfConfigured() {
        guard configuration.autoStartBotOnLaunch,
              !botToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        startBot()
    }

    func loadTokenAndAutoStart() {
        let store = keychainStore
        activity = "Lendo o token do Keychain…"
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                do {
                    return (try store.readToken(), nil as String?)
                } catch {
                    return ("", error.localizedDescription)
                }
            }.value
            if let errorMessage = outcome.1 {
                activity = errorMessage
                return
            }
            botToken = outcome.0
            activity = botToken.isEmpty
                ? "Token do Telegram ainda não configurado."
                : "Token carregado do Keychain."
            autoStartIfConfigured()
        }
    }

    func stopBot() {
        Task { await service.stop() }
        botStatus = .stopped
        runningJobs = 0
        queuedJobs = 0
        isPairing = false
        pairingCode = ""
        pairingResetTask?.cancel()
        activity = "Bot parado."
    }

    func beginPairing() {
        guard botStatus.isRunning else {
            activity = "Inicie o bot antes de abrir o pareamento."
            return
        }
        isPairing = true
        pairingCode = ""
        activity = "Gerando código de pareamento…"
        Task { [weak self] in
            guard let self else { return }
            let code = await service.enablePairing(for: 60)
            guard self.isPairing else { return }
            self.pairingCode = code
            self.activity = "Escaneie o QR ou envie /parear \(code) ao bot em até 60 segundos."
        }
        pairingResetTask?.cancel()
        pairingResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled else { return }
            self?.isPairing = false
            self?.pairingCode = ""
            self?.activity = "Tempo de pareamento encerrado."
        }
    }

    func addManualUser() {
        let user = AuthorizedUser(
            displayName: "Novo usuário",
            telegramUserID: ""
        )
        configuration.users.append(user)
        selectedUserID = user.id
    }

    func removeSelectedUser() {
        guard let selectedUserID else { return }
        configuration.users.removeAll { $0.id == selectedUserID }
        self.selectedUserID = configuration.users.first?.id
    }

    func addFolder(_ url: URL, access: FolderAccess = .read, to userID: UUID) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              let index = configuration.users.firstIndex(where: { $0.id == userID }) else {
            activity = "Selecione uma pasta existente."
            return
        }
        let canonical = PermissionProfileBuilder.canonicalPath(url.path)
        if let existing = configuration.users[index].folderGrants.firstIndex(
            where: { PermissionProfileBuilder.canonicalPath($0.path) == canonical }
        ) {
            configuration.users[index].folderGrants[existing].access = access
        } else {
            configuration.users[index].folderGrants.append(
                FolderGrant(path: canonical, access: access)
            )
        }
        activity = "Permissão adicionada para \(url.lastPathComponent)."
    }

    func chooseCodexExecutable() {
        let panel = NSOpenPanel()
        panel.title = "Selecione o executável do Codex"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            configuration.codexExecutablePath = url.path
            refreshModels()
        }
    }

    func refreshModels() {
        guard !isRefreshingModels else { return }
        isRefreshingModels = true
        modelCatalogStatus = "Consultando o Codex instalado…"
        let configuredPath = configuration.codexExecutablePath
        Task {
            defer { isRefreshingModels = false }
            do {
                availableModels = try await modelCatalog.discover(
                    configuredExecutablePath: configuredPath
                )
                modelCatalogStatus = "\(availableModels.count) modelos disponíveis nesta conta."
            } catch {
                modelCatalogStatus = error.localizedDescription
            }
        }
    }

    func refreshSessionCounts() {
        let identifiers = configuration.users.map(\.telegramUserID)
        Task {
            do {
                sessionTurnCounts = try await sessionStore.counts(
                    for: identifiers
                )
            } catch {
                activity = "Não consegui ler as sessões: \(error.localizedDescription)"
            }
        }
    }

    func refreshGoogleCalendarStatus() {
        Task {
            do {
                googleCalendarEmail = try await googleCalendar.validateCredentials()
                googleCalendarStatus = "Service account autenticada; compartilhe calendários com o e-mail abaixo."
            } catch {
                googleCalendarEmail = ""
                googleCalendarStatus = error.localizedDescription
            }
        }
    }

    func copyGoogleCalendarEmail() {
        guard !googleCalendarEmail.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(googleCalendarEmail, forType: .string)
        activity = "E-mail da service account copiado."
    }

    func addCalendar(to userID: UUID) {
        guard let index = configuration.users.firstIndex(where: { $0.id == userID }) else { return }
        let grant = CalendarGrant(
            calendarID: "",
            displayName: "Novo calendário",
            access: .read
        )
        configuration.users[index].calendarGrants.append(grant)
        calendarVerification[grant.id] = "Informe o ID e compartilhe o calendário no Google."
    }

    func verifyCalendar(grantID: UUID, for userID: UUID) {
        guard let userIndex = configuration.users.firstIndex(where: { $0.id == userID }),
              let grantIndex = configuration.users[userIndex].calendarGrants.firstIndex(
                where: { $0.id == grantID }
              ) else { return }
        let grant = configuration.users[userIndex].calendarGrants[grantIndex]
        calendarVerification[grantID] = "Consultando o Google…"
        Task {
            do {
                let verified = try await googleCalendar.verifyCalendar(
                    calendarID: grant.calendarID
                )
                guard let maximumAccess = verified.maximumAccess else {
                    calendarVerification[grantID] = "Acesso insuficiente no Google: \(verified.accessRole)."
                    return
                }
                if grant.access == .write, maximumAccess != .write {
                    calendarVerification[grantID] = "Google confirmou somente leitura; conceda ‘Fazer alterações nos eventos’."
                    return
                }
                guard let currentUserIndex = configuration.users.firstIndex(
                    where: { $0.id == userID }
                ), let currentGrantIndex = configuration.users[currentUserIndex].calendarGrants.firstIndex(
                    where: { $0.id == grantID }
                ) else { return }
                configuration.users[currentUserIndex].calendarGrants[currentGrantIndex].calendarID = verified.id
                configuration.users[currentUserIndex].calendarGrants[currentGrantIndex].displayName = verified.displayName
                calendarVerification[grantID] = "Verificado pelo Google: \(verified.accessRole)."
                activity = "Calendário \(verified.displayName) verificado."
            } catch {
                calendarVerification[grantID] = error.localizedDescription
            }
        }
    }

    func sessionTurnCount(for userID: UUID) -> Int {
        guard let user = configuration.users.first(where: { $0.id == userID }) else {
            return 0
        }
        return sessionTurnCounts[
            user.telegramUserID.trimmingCharacters(in: .whitespacesAndNewlines)
        ] ?? 0
    }

    func startNewSession(for userID: UUID) {
        guard let user = configuration.users.first(where: { $0.id == userID }) else { return }
        let telegramID = user.telegramUserID
            .trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                try await sessionStore.startNewSession(for: telegramID)
                sessionTurnCounts[telegramID] = 0
                activity = "A próxima mensagem de \(user.displayName) iniciará uma nova sessão."
            } catch {
                activity = "Não consegui iniciar uma nova sessão: \(error.localizedDescription)"
            }
        }
    }

    func revealDataFolder() {
        try? paths.createDirectories()
        NSWorkspace.shared.activateFileViewerSelecting([paths.root])
    }

    func revealLog() {
        NSWorkspace.shared.activateFileViewerSelecting([paths.logFile])
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        LaunchAtLoginPreference.setEnabled(enabled)
        launchAtLoginEnabled = enabled
        synchronizeLaunchAtLogin(reportActivity: true)
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func synchronizeLaunchAtLogin(reportActivity: Bool = false) {
        do {
            let status = SMAppService.mainApp.status
            if launchAtLoginEnabled {
                if status == .notRegistered {
                    try SMAppService.mainApp.register()
                }
            } else if status == .enabled || status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
            updateLaunchAtLoginStatus()
            if reportActivity {
                activity = launchAtLoginStatus
            }
        } catch {
            updateLaunchAtLoginStatus()
            activity = "Não consegui alterar a abertura automática: \(error.localizedDescription)"
        }
    }

    private func updateLaunchAtLoginStatus() {
        guard launchAtLoginEnabled else {
            launchAtLoginStatus = "O app não será aberto automaticamente."
            return
        }

        switch SMAppService.mainApp.status {
        case .enabled:
            launchAtLoginStatus = "Ativado. O app abrirá automaticamente ao iniciar sua sessão."
        case .requiresApproval:
            launchAtLoginStatus = "Aguardando aprovação em Ajustes do Sistema > Geral > Itens de Início."
        case .notRegistered:
            launchAtLoginStatus = "A abertura automática ainda não foi registrada pelo macOS."
        case .notFound:
            launchAtLoginStatus = "A abertura automática não está disponível para esta cópia do app."
        @unknown default:
            launchAtLoginStatus = "Não foi possível confirmar o item de início no macOS."
        }
    }

    private func completePairing(telegramID: Int64, name: String) {
        isPairing = false
        pairingCode = ""
        pairingResetTask?.cancel()
        if let existing = configuration.users.first(where: {
            $0.parsedTelegramUserID == telegramID
        }) {
            selectedUserID = existing.id
            activity = "@\(telegramID) já estava autorizado."
            return
        }
        let user = AuthorizedUser(
            displayName: name.isEmpty ? "Usuário Telegram" : name,
            telegramUserID: String(telegramID)
        )
        configuration.users.append(user)
        selectedUserID = user.id
        activity = "\(user.displayName) foi pareado. Agora configure as pastas."
    }

    private func persistConfiguration() {
        guard !isInitializing else { return }
        do {
            try configurationStore.save(configuration)
        } catch {
            activity = "Falha ao salvar a configuração: \(error.localizedDescription)"
        }
    }
}
