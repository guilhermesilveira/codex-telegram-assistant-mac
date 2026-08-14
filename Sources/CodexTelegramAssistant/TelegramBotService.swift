import Foundation

actor TelegramBotService {
    typealias ConfigurationProvider = @MainActor () -> AppConfiguration
    typealias PairingHandler = @MainActor (Int64, String) -> Void
    typealias StatusHandler = @MainActor (String) -> Void

    private let paths: AppPaths
    private let runner: CodexRunner
    private let transcriber: SpeechTranscriber
    private let voiceRenderer: VoiceRenderer
    private let logger: EventLogger

    private var api: TelegramAPI?
    private var pollingTask: Task<Void, Never>?
    private var pairingDeadline: Date?
    private var configurationProvider: ConfigurationProvider?
    private var pairingHandler: PairingHandler?
    private var statusHandler: StatusHandler?
    private var executablePath = ""

    init(
        paths: AppPaths,
        runner: CodexRunner,
        transcriber: SpeechTranscriber,
        voiceRenderer: VoiceRenderer,
        logger: EventLogger
    ) {
        self.paths = paths
        self.runner = runner
        self.transcriber = transcriber
        self.voiceRenderer = voiceRenderer
        self.logger = logger
    }

    func start(
        token: String,
        configurationProvider: @escaping ConfigurationProvider,
        pairingHandler: @escaping PairingHandler,
        statusHandler: @escaping StatusHandler
    ) async throws -> BotIdentity {
        stop()
        let api = try TelegramAPI(token: token)
        let identity = try await api.getMe()
        let configuration = await configurationProvider()
        try await api.deleteWebhook(
            dropPendingUpdates: configuration.discardPendingMessagesOnStart
        )
        self.api = api
        self.configurationProvider = configurationProvider
        self.pairingHandler = pairingHandler
        self.statusHandler = statusHandler
        self.executablePath = configuration.codexExecutablePath
        logger.log("Bot iniciado como @\(identity.username).")
        pollingTask = Task { [weak self] in
            await self?.pollLoop()
        }
        return identity
    }

    func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        api = nil
        pairingDeadline = nil
        logger.log("Bot parado.")
    }

    func enablePairing(for seconds: TimeInterval = 60) {
        pairingDeadline = Date().addingTimeInterval(seconds)
        logger.log("Pareamento habilitado por \(Int(seconds)) segundos.")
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
        let pairingEnabled = pairingDeadline.map { $0 > Date() } ?? false
        let decision = AuthorizationPolicy.decide(
            configuration: configuration,
            senderID: message.senderID,
            chatType: message.chatType,
            pairingEnabled: pairingEnabled
        )

        switch decision {
        case .rejected:
            logger.log("Mensagem rejeitada de usuário não autorizado \(message.senderID).")
            return
        case .pairingCandidate:
            pairingDeadline = nil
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
            await processAuthorized(
                message,
                user: user,
                configuration: configuration,
                api: api
            )
        }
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
            try? await api.sendMessage(
                chatID: message.chatID,
                text: "Recebi. Estou trabalhando nisso agora."
            )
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

            let request = CodexRunRequest(
                user: user,
                prompt: prompt,
                runDirectory: runDirectory,
                attachmentURL: attachmentURL,
                attachmentIsImage: attachmentIsImage,
                model: configuration.model,
                enableWebSearch: configuration.enableWebSearch
            )
            let response = try await runner.run(
                request,
                configuredExecutablePath: executablePath
            ) { [weak self] progress in
                Task { await self?.emitStatus(progress) }
            }
            try await api.sendMessage(chatID: message.chatID, text: response)
            if user.replyWithVoice {
                do {
                    let voiceURL = try await voiceRenderer.render(text: response, in: runDirectory)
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
        try? FileManager.default.removeItem(at: runDirectory)
    }

    private func emitStatus(_ message: String) async {
        if let statusHandler { await statusHandler(message) }
    }
}
