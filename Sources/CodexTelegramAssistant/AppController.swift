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
    @Published var launchAtLoginEnabled = false

    let paths: AppPaths
    private let configurationStore: ConfigurationStore
    private let keychainStore: KeychainStore
    private let logger: EventLogger
    private let runner: CodexRunner
    private let service: TelegramBotService
    private var isInitializing = true
    private var pairingResetTask: Task<Void, Never>?

    init() {
        let paths = AppPaths()
        self.paths = paths
        let logger = EventLogger(fileURL: paths.logFile)
        self.logger = logger
        configurationStore = ConfigurationStore(paths: paths)
        keychainStore = KeychainStore()
        runner = CodexRunner(paths: paths, logger: logger)
        service = TelegramBotService(
            paths: paths,
            runner: runner,
            transcriber: SpeechTranscriber(),
            voiceRenderer: VoiceRenderer(),
            logger: logger
        )
        configuration = (try? configurationStore.load()) ?? .empty
        botToken = (try? keychainStore.readToken()) ?? ""
        selectedUserID = configuration.users.first?.id
        launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
        isInitializing = false
        logger.log("Aplicativo aberto.")

        if configuration.codexExecutablePath.isEmpty,
           let detected = runner.discoverExecutable(configuredPath: "") {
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
        saveToken()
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

    func stopBot() {
        Task { await service.stop() }
        botStatus = .stopped
        isPairing = false
        pairingResetTask?.cancel()
        activity = "Bot parado."
    }

    func beginPairing() {
        guard botStatus.isRunning else {
            activity = "Inicie o bot antes de abrir o pareamento."
            return
        }
        isPairing = true
        activity = "Pareamento aberto por 60 segundos. Envie qualquer mensagem privada ao bot."
        Task { await service.enablePairing(for: 60) }
        pairingResetTask?.cancel()
        pairingResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled else { return }
            self?.isPairing = false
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
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
            activity = launchAtLoginEnabled
                ? "O aplicativo será aberto ao iniciar a sessão."
                : "A abertura automática foi desativada."
        } catch {
            launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
            activity = "Não consegui alterar a abertura automática: \(error.localizedDescription)"
        }
    }

    private func completePairing(telegramID: Int64, name: String) {
        isPairing = false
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
