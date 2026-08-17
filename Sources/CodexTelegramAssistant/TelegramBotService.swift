import Foundation

actor TelegramBotService {
    typealias ConfigurationProvider = @MainActor () -> AppConfiguration
    typealias PairingHandler = @MainActor (Int64, String) -> Void
    typealias StatusHandler = @MainActor (String) -> Void
    typealias QueueStatusHandler = @MainActor (Int, Int) -> Void
    typealias SessionChangedHandler = @MainActor (String, Int) -> Void

    private struct QueuedJob {
        let message: PreparedTelegramMessage
        let user: AuthorizedUser
        let configuration: AppConfiguration
    }

    private struct PairingSession {
        let code: String
        let deadline: Date
    }

    private enum PendingCalendarAction {
        case create(grant: CalendarGrant, title: String, start: Date, end: Date)
        case delete(grant: CalendarGrant, eventID: String)
    }

    private struct PendingCalendarConfirmation {
        let telegramUserID: String
        let chatID: Int64
        let expiresAt: Date
        let action: PendingCalendarAction
    }

    private let paths: AppPaths
    private let runner: CodexRunner
    private let transcriber: SpeechTranscriber
    private let voiceRenderer: VoiceRenderer
    private let logger: EventLogger
    private let sessionStore: CodexSessionStore
    private let googleCalendar: GoogleCalendarService
    private let calendarInterpreter: CalendarIntentInterpreter

    private var api: TelegramAPI?
    private var pollingTask: Task<Void, Never>?
    private var startupNotificationTask: Task<Void, Never>?
    private var workerTask: Task<Void, Never>?
    private var queuedJobs: [QueuedJob] = []
    private var runningJobs = 0
    private var pairingSession: PairingSession?
    private var configurationProvider: ConfigurationProvider?
    private var pairingHandler: PairingHandler?
    private var statusHandler: StatusHandler?
    private var queueStatusHandler: QueueStatusHandler?
    private var sessionChangedHandler: SessionChangedHandler?
    private let maximumQueuedJobs = 50
    private var pendingCalendarConfirmations: [String: PendingCalendarConfirmation] = [:]

    init(
        paths: AppPaths,
        runner: CodexRunner,
        transcriber: SpeechTranscriber,
        voiceRenderer: VoiceRenderer,
        logger: EventLogger,
        sessionStore: CodexSessionStore,
        googleCalendar: GoogleCalendarService
    ) {
        self.paths = paths
        self.runner = runner
        self.transcriber = transcriber
        self.voiceRenderer = voiceRenderer
        self.logger = logger
        self.sessionStore = sessionStore
        self.googleCalendar = googleCalendar
        self.calendarInterpreter = CalendarIntentInterpreter(runner: runner)
    }

    func start(
        token: String,
        configurationProvider: @escaping ConfigurationProvider,
        pairingHandler: @escaping PairingHandler,
        statusHandler: @escaping StatusHandler,
        queueStatusHandler: @escaping QueueStatusHandler,
        sessionChangedHandler: @escaping SessionChangedHandler
    ) async throws -> BotIdentity {
        await stop()
        let api = try TelegramAPI(token: token)
        let identity = try await api.getMe()
        let configuration = await configurationProvider()
        do {
            try await api.setCommands(BotCommandCatalog.menuCommands)
            logger.log("Comandos do menu do Telegram registrados.")
        } catch {
            logger.log("Não foi possível registrar os comandos do Telegram: \(error.localizedDescription)")
        }
        try await api.deleteWebhook(
            dropPendingUpdates: configuration.discardPendingMessagesOnStart
        )
        self.api = api
        self.configurationProvider = configurationProvider
        self.pairingHandler = pairingHandler
        self.statusHandler = statusHandler
        self.queueStatusHandler = queueStatusHandler
        self.sessionChangedHandler = sessionChangedHandler
        logger.log("Bot iniciado como @\(identity.username).")
        await emitQueueStatus()
        pollingTask = Task { [weak self] in
            await self?.pollLoop()
        }
        startupNotificationTask = Task { [weak self] in
            await self?.sendStartupNotifications(
                using: api,
                configuration: configuration
            )
        }
        return identity
    }

    func stop() async {
        pollingTask?.cancel()
        pollingTask = nil
        startupNotificationTask?.cancel()
        startupNotificationTask = nil
        workerTask?.cancel()
        workerTask = nil
        queuedJobs.removeAll()
        pendingCalendarConfirmations.removeAll()
        runningJobs = 0
        api = nil
        pairingSession = nil
        await emitQueueStatus()
        logger.log("Bot parado.")
    }

    private func sendStartupNotifications(
        using api: TelegramAPI,
        configuration: AppConfiguration
    ) async {
        let recipients = BotStartupNotification.recipientIDs(in: configuration)
        var delivered = 0

        for chatID in recipients {
            guard !Task.isCancelled else { return }
            do {
                try await api.sendMessage(
                    chatID: chatID,
                    text: BotStartupNotification.message
                )
                delivered += 1
            } catch {
                logger.log(
                    "Falha ao avisar usuário autorizado \(chatID): \(error.localizedDescription)"
                )
            }
        }

        guard !Task.isCancelled else { return }
        logger.log(
            "Aviso de disponibilidade enviado a \(delivered) de \(recipients.count) usuários autorizados."
        )
    }

    func enablePairing(for seconds: TimeInterval = 60) -> String {
        let code = PairingCode.generate()
        pairingSession = PairingSession(
            code: code,
            deadline: Date().addingTimeInterval(seconds)
        )
        logger.log("Pareamento por código habilitado por \(Int(seconds)) segundos.")
        return code
    }

    private func pollLoop() async {
        var offset: Int64?
        var retrySeconds: UInt64 = 1
        while !Task.isCancelled, let api {
            do {
                let messages = try await api.getUpdates(offset: offset)
                retrySeconds = 1
                for message in messages {
                    if Task.isCancelled { return }
                    offset = max(offset ?? 0, message.updateID + 1)
                    await handle(message, api: api)
                }
            } catch is CancellationError {
                return
            } catch {
                logger.log("Falha no polling do Telegram: \(error.localizedDescription)")
                await emitStatus("Telegram indisponível; tentando novamente…")
                try? await Task.sleep(nanoseconds: retrySeconds * 1_000_000_000)
                retrySeconds = min(retrySeconds * 2, 30)
            }
        }
    }

    private func handle(_ message: PreparedTelegramMessage, api: TelegramAPI) async {
        guard let configurationProvider else { return }
        let configuration = await configurationProvider()
        if let pairingSession, pairingSession.deadline <= Date() {
            self.pairingSession = nil
        }
        let pairingCodeMatches = pairingSession.map {
            PairingCode.matches(messageText: message.text, code: $0.code)
        } ?? false
        let decision = AuthorizationPolicy.decide(
            configuration: configuration,
            senderID: message.senderID,
            chatType: message.chatType,
            pairingCodeMatches: pairingCodeMatches
        )

        switch decision {
        case .rejected:
            logger.log("Mensagem rejeitada de usuário não autorizado \(message.senderID).")
            return
        case .pairingCandidate:
            pairingSession = nil
            if let pairingHandler {
                await pairingHandler(message.senderID, message.senderName)
            }
            try? await api.sendMessage(
                chatID: message.chatID,
                text: "Pareamento concluído. Configure as pastas e permissões no aplicativo do Mac."
            )
            logger.log("Usuário \(message.senderID) pareado.")
            return
        case .authorized(let user):
            await enqueue(message, user: user, configuration: configuration, api: api)
        }
    }

    private func enqueue(
        _ message: PreparedTelegramMessage,
        user: AuthorizedUser,
        configuration: AppConfiguration,
        api: TelegramAPI
    ) async {
        guard queuedJobs.count < maximumQueuedJobs else {
            try? await api.sendMessage(
                chatID: message.chatID,
                text: "A fila está cheia. Tente novamente quando alguma solicitação terminar."
            )
            logger.log("Fila cheia; mensagem recusada do usuário \(message.senderID).")
            return
        }
        queuedJobs.append(QueuedJob(
            message: message,
            user: user,
            configuration: configuration
        ))
        let waitsBehindRunningJob = runningJobs > 0 || queuedJobs.count > 1
        let acknowledgement = waitsBehindRunningJob
            ? "Recebi. Sua solicitação está na fila (posição \(queuedJobs.count))."
            : "Recebi. Vou começar agora."
        try? await api.sendMessage(chatID: message.chatID, text: acknowledgement)
        await emitQueueStatus()
        startWorkerIfNeeded()
    }

    private func startWorkerIfNeeded() {
        guard workerTask == nil else { return }
        workerTask = Task { [weak self] in
            await self?.workerLoop()
        }
    }

    private func workerLoop() async {
        while !Task.isCancelled {
            guard !queuedJobs.isEmpty, let api else {
                workerTask = nil
                runningJobs = 0
                await emitQueueStatus()
                return
            }
            let job = queuedJobs.removeFirst()
            runningJobs = 1
            await emitQueueStatus()
            await processAuthorized(
                job.message,
                user: job.user,
                configuration: job.configuration,
                api: api
            )
            runningJobs = 0
            await emitQueueStatus()
        }
        workerTask = nil
        runningJobs = 0
        await emitQueueStatus()
    }

    private func processAuthorized(
        _ message: PreparedTelegramMessage,
        user: AuthorizedUser,
        configuration: AppConfiguration,
        api: TelegramAPI
    ) async {
        let runDirectory = paths.runs.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: runDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            defer { try? FileManager.default.removeItem(at: runDirectory) }
            try? await api.sendTyping(chatID: message.chatID)
            await emitStatus("Atendendo \(user.displayName)…")

            var attachmentURL: URL?
            var attachmentIsImage = false
            var prompt = message.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let attachment = message.attachment {
                let maximum = max(1, configuration.maximumAttachmentMegabytes) * 1_024 * 1_024
                attachmentURL = try await api.downloadAttachment(
                    attachment,
                    into: runDirectory,
                    maximumBytes: maximum
                )
                attachmentIsImage = attachment.kind == .image
                switch attachment.kind {
                case .voice, .audio:
                    await emitStatus("Transcrevendo áudio de \(user.displayName)…")
                    let transcript = try await transcriber.transcribe(fileURL: attachmentURL!)
                    prompt = prompt.isEmpty
                        ? transcript
                        : "\(prompt)\n\nTranscrição do áudio:\n\(transcript)"
                case .document:
                    if prompt.isEmpty { prompt = "Leia e analise o documento anexado." }
                case .image:
                    if prompt.isEmpty { prompt = "Analise a imagem anexada." }
                }
            }
            guard !prompt.isEmpty else {
                try await api.sendMessage(
                    chatID: message.chatID,
                    text: "Envie um texto, áudio, imagem ou documento com uma solicitação."
                )
                return
            }

            if NewSessionCommand.matches(prompt) {
                try await sessionStore.startNewSession(for: user.telegramUserID)
                if let sessionChangedHandler {
                    await sessionChangedHandler(user.telegramUserID, 0)
                }
                try await api.sendMessage(
                    chatID: message.chatID,
                    text: "NOVA SESSÃO iniciada. Sua próxima mensagem começará uma conversa nova com o Codex."
                )
                return
            }

            if BotHelpContent.isHelpRequest(prompt) {
                let serviceAccountEmail = try? await googleCalendar.serviceAccountEmail()
                try await api.sendMessage(
                    chatID: message.chatID,
                    text: BotHelpContent.message(
                        for: user,
                        serviceAccountEmail: serviceAccountEmail
                    )
                )
                return
            }

            if await handleCalendarRequest(
                prompt,
                user: user,
                configuration: configuration,
                runDirectory: runDirectory,
                chatID: message.chatID,
                api: api
            ) {
                return
            }

            let sessionContext: CodexSessionContext
            do {
                sessionContext = try await sessionStore.context(for: user.telegramUserID)
            } catch {
                logger.log("Sessão indisponível para \(user.telegramUserID): \(error.localizedDescription)")
                throw error
            }

            let request = CodexRunRequest(
                user: user,
                prompt: prompt,
                bootstrapHistory: sessionContext.bootstrapHistory,
                sessionID: sessionContext.activeSession?.threadID,
                persistSession: true,
                runDirectory: runDirectory,
                attachmentURL: attachmentURL,
                attachmentIsImage: attachmentIsImage,
                model: configuration.model,
                enableWebSearch: configuration.enableWebSearch
            )
            let result = try await runner.run(
                request,
                configuredExecutablePath: configuration.codexExecutablePath
            ) { [weak self] event in
                switch event {
                case .status(let progress):
                    Task { await self?.emitStatus(progress) }
                case .contextCompacting:
                    Task {
                        await self?.emitStatus("Sessão longa; o Codex está compactando o contexto…")
                        try? await api.sendMessage(
                            chatID: message.chatID,
                            text: "Esta sessão ficou longa. Estou compactando o contexto para continuar sem começar uma conversa nova."
                        )
                    }
                }
            }
            guard let sessionID = result.sessionID else {
                throw CodexRunnerError.missingSessionID
            }
            let count = try await sessionStore.recordTurn(
                threadID: sessionID,
                for: user.telegramUserID
            )
            if let sessionChangedHandler {
                await sessionChangedHandler(user.telegramUserID, count)
            }
            try await api.sendMessage(chatID: message.chatID, text: result.response)
            if user.replyWithVoice {
                do {
                    let voiceURL = try await voiceRenderer.render(text: result.response, in: runDirectory)
                    try await api.sendVoice(chatID: message.chatID, fileURL: voiceURL)
                } catch {
                    logger.log("Resposta de voz não enviada: \(error.localizedDescription)")
                }
            }
            await emitStatus("Resposta enviada para \(user.displayName).")
        } catch {
            logger.log("Falha ao atender \(user.telegramUserID): \(error.localizedDescription)")
            try? await api.sendMessage(
                chatID: message.chatID,
                text: "Não consegui concluir: \(error.localizedDescription)"
            )
            await emitStatus("Falha: \(error.localizedDescription)")
        }
    }

    private func emitStatus(_ message: String) async {
        if let statusHandler { await statusHandler(message) }
    }

    private func emitQueueStatus() async {
        if let queueStatusHandler {
            await queueStatusHandler(runningJobs, queuedJobs.count)
        }
    }

    private func handleCalendarRequest(
        _ prompt: String,
        user: AuthorizedUser,
        configuration: AppConfiguration,
        runDirectory: URL,
        chatID: Int64,
        api: TelegramAPI
    ) async -> Bool {
        purgeExpiredCalendarConfirmations()
        if let code = confirmationCode(from: prompt) {
            await executeCalendarConfirmation(
                code: code,
                user: user,
                chatID: chatID,
                api: api
            )
            return true
        }

        let normalized = normalizedText(prompt)
        if normalized == "/calendarios" || normalized == "calendarios" {
            let response = user.calendarGrants.isEmpty
                ? "Você ainda não tem calendários autorizados. Configure-os no aplicativo do Mac."
                : user.calendarGrants.map { "• \($0.displayName): \($0.access.title)" }.joined(separator: "\n")
                    + "\n\nAbrir Google Calendar: https://calendar.google.com/calendar/"
            try? await api.sendMessage(chatID: chatID, text: response)
            return true
        }

        guard CalendarIntentInterpreter.mightContainCalendarIntent(prompt) else { return false }
        guard !user.calendarGrants.isEmpty else {
            try? await api.sendMessage(
                chatID: chatID,
                text: "Você ainda não tem nenhum calendário autorizado no aplicativo do Mac."
            )
            return true
        }

        do {
            await emitStatus("Interpretando solicitação de calendário…")
            let intentDirectory = runDirectory.appendingPathComponent("CalendarIntent", isDirectory: true)
            let intent = try await calendarInterpreter.interpret(
                text: prompt,
                user: user,
                configuration: configuration,
                runDirectory: intentDirectory
            )
            switch intent.intent {
            case .none:
                if !intent.response.isEmpty {
                    try await api.sendMessage(chatID: chatID, text: intent.response)
                    return true
                }
                return false
            case .list:
                try await handleCalendarList(intent, user: user, chatID: chatID, api: api)
            case .create:
                try await prepareCalendarCreate(intent, user: user, chatID: chatID, api: api)
            case .delete:
                try await prepareCalendarDelete(intent, user: user, chatID: chatID, api: api)
            }
            return true
        } catch {
            logger.log("Falha no Google Calendar para \(user.telegramUserID): \(error.localizedDescription)")
            try? await api.sendMessage(
                chatID: chatID,
                text: "Não consegui processar o calendário: \(error.localizedDescription)"
            )
            return true
        }
    }

    private func handleCalendarList(
        _ intent: CalendarIntent,
        user: AuthorizedUser,
        chatID: Int64,
        api: TelegramAPI
    ) async throws {
        guard let start = Self.parseISODate(intent.start),
              let end = Self.parseISODate(intent.end),
              end > start,
              end.timeIntervalSince(start) <= 32 * 86_400 else {
            throw GoogleCalendarError.api(400, "período inválido ou maior que 32 dias")
        }
        let grants = try matchingCalendarGrants(
            named: intent.calendar,
            user: user,
            requiresWrite: false,
            allowAllWhenUnspecified: true
        )
        var sections: [String] = []
        for grant in grants {
            let events = try await googleCalendar.listEvents(
                calendarID: grant.calendarID,
                from: start,
                to: end
            )
            let lines = events.isEmpty
                ? "Nenhum compromisso."
                : events.map { event in
                    let identifier = grant.access == .write ? " — ID `\(event.id)`" : ""
                    let link = event.htmlLink.map { "\n  \($0)" } ?? ""
                    return "• \(Self.eventDateFormatter.string(from: event.start)) — \(event.summary)\(identifier)\(link)"
                }.joined(separator: "\n")
            sections.append("\(grant.displayName):\n\(lines)")
        }
        try await api.sendMessage(chatID: chatID, text: sections.joined(separator: "\n\n"))
    }

    private func prepareCalendarCreate(
        _ intent: CalendarIntent,
        user: AuthorizedUser,
        chatID: Int64,
        api: TelegramAPI
    ) async throws {
        guard let title = intent.title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty,
              title.count <= 300,
              let start = Self.parseISODate(intent.start),
              let end = Self.parseISODate(intent.end),
              end > start,
              end.timeIntervalSince(start) <= 24 * 3_600 else {
            throw GoogleCalendarError.api(400, "título, início ou fim inválido")
        }
        let grants = try matchingCalendarGrants(
            named: intent.calendar,
            user: user,
            requiresWrite: true,
            allowAllWhenUnspecified: false
        )
        guard let grant = grants.first else { throw GoogleCalendarError.invalidResponse }
        let verified = try await googleCalendar.verifyCalendar(calendarID: grant.calendarID)
        guard verified.maximumAccess == .write else {
            throw GoogleCalendarError.api(403, "o Google não concedeu escrita nesse calendário")
        }
        let code = newConfirmationCode()
        pendingCalendarConfirmations[code] = PendingCalendarConfirmation(
            telegramUserID: user.telegramUserID,
            chatID: chatID,
            expiresAt: Date().addingTimeInterval(600),
            action: .create(grant: grant, title: title, start: start, end: end)
        )
        let message = """
        Confirmar criação?
        Calendário: \(grant.displayName)
        Evento: \(title)
        Início: \(Self.eventDateFormatter.string(from: start))
        Fim: \(Self.eventDateFormatter.string(from: end))

        Responda `CONFIRMAR \(code)` em até 10 minutos, ou ignore para cancelar.
        """
        try await api.sendMessage(chatID: chatID, text: message)
    }

    private func prepareCalendarDelete(
        _ intent: CalendarIntent,
        user: AuthorizedUser,
        chatID: Int64,
        api: TelegramAPI
    ) async throws {
        guard let eventID = intent.eventID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !eventID.isEmpty else {
            throw GoogleCalendarError.api(400, "informe o ID exibido na agenda")
        }
        let grants = try matchingCalendarGrants(
            named: intent.calendar,
            user: user,
            requiresWrite: true,
            allowAllWhenUnspecified: false
        )
        guard let grant = grants.first else { throw GoogleCalendarError.invalidResponse }
        let verified = try await googleCalendar.verifyCalendar(calendarID: grant.calendarID)
        guard verified.maximumAccess == .write else {
            throw GoogleCalendarError.api(403, "o Google não concedeu escrita nesse calendário")
        }
        let code = newConfirmationCode()
        pendingCalendarConfirmations[code] = PendingCalendarConfirmation(
            telegramUserID: user.telegramUserID,
            chatID: chatID,
            expiresAt: Date().addingTimeInterval(600),
            action: .delete(grant: grant, eventID: eventID)
        )
        try await api.sendMessage(
            chatID: chatID,
            text: "Apagar o evento `\(eventID)` de \(grant.displayName)? Responda `CONFIRMAR \(code)` em até 10 minutos."
        )
    }

    private func executeCalendarConfirmation(
        code: String,
        user: AuthorizedUser,
        chatID: Int64,
        api: TelegramAPI
    ) async {
        guard let pending = pendingCalendarConfirmations[code],
              pending.telegramUserID == user.telegramUserID,
              pending.chatID == chatID,
              pending.expiresAt > Date() else {
            try? await api.sendMessage(chatID: chatID, text: "Confirmação inválida ou expirada.")
            return
        }
        pendingCalendarConfirmations.removeValue(forKey: code)
        do {
            switch pending.action {
            case .create(let grant, let title, let start, let end):
                let event = try await googleCalendar.createEvent(
                    calendarID: grant.calendarID,
                    title: title,
                    start: start,
                    end: end,
                    timeZone: "America/Sao_Paulo"
                )
                try await api.sendMessage(
                    chatID: chatID,
                    text: "Evento criado em \(grant.displayName): \(event.summary), \(Self.eventDateFormatter.string(from: event.start))."
                )
            case .delete(let grant, let eventID):
                try await googleCalendar.deleteEvent(
                    calendarID: grant.calendarID,
                    eventID: eventID
                )
                try await api.sendMessage(chatID: chatID, text: "Evento apagado de \(grant.displayName).")
            }
        } catch {
            try? await api.sendMessage(
                chatID: chatID,
                text: "Não consegui concluir no Google Calendar: \(error.localizedDescription)"
            )
        }
    }

    private func matchingCalendarGrants(
        named name: String?,
        user: AuthorizedUser,
        requiresWrite: Bool,
        allowAllWhenUnspecified: Bool
    ) throws -> [CalendarGrant] {
        let eligible = user.calendarGrants.filter { !requiresWrite || $0.access == .write }
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            let normalizedName = normalizedText(name)
            let matches = eligible.filter {
                normalizedText($0.displayName) == normalizedName ||
                normalizedText($0.calendarID) == normalizedName
            }
            guard !matches.isEmpty else {
                throw GoogleCalendarError.api(403, "calendário não autorizado para esse usuário")
            }
            return matches
        }
        if allowAllWhenUnspecified { return eligible }
        guard eligible.count == 1 else {
            throw GoogleCalendarError.api(400, "informe qual calendário deseja usar")
        }
        return eligible
    }

    private func confirmationCode(from text: String) -> String? {
        let components = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
        guard components.count == 2,
              ["confirmar", "/confirmar"].contains(components[0].lowercased()) else { return nil }
        return components[1].uppercased()
    }

    private func newConfirmationCode() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6)).uppercased()
    }

    private func purgeExpiredCalendarConfirmations() {
        pendingCalendarConfirmations = pendingCalendarConfirmations.filter { $0.value.expiresAt > Date() }
    }

    private func normalizedText(_ value: String) -> String {
        value.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "pt_BR")
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseISODate(_ value: String?) -> Date? {
        guard let value else { return nil }
        return fractionalISOFormatter.date(from: value) ?? isoFormatter.date(from: value)
    }

    private static let fractionalISOFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let eventDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.timeZone = TimeZone(identifier: "America/Sao_Paulo")
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()
}
