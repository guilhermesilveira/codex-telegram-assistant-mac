import Foundation

enum FolderAccess: String, Codable, CaseIterable, Identifiable {
    case read
    case write

    var id: String { rawValue }

    var title: String {
        switch self {
        case .read: return "Somente leitura"
        case .write: return "Leitura e escrita"
        }
    }

    var shortTitle: String {
        switch self {
        case .read: return "Ler"
        case .write: return "Escrever"
        }
    }
}

struct FolderGrant: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var path: String
    var access: FolderAccess

    var displayName: String {
        URL(fileURLWithPath: path).lastPathComponent
    }
}

enum CalendarAccess: String, Codable, CaseIterable, Identifiable {
    case read
    case write

    var id: String { rawValue }
    var title: String { self == .read ? "Somente leitura" : "Leitura e escrita" }
}

struct CalendarGrant: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var calendarID: String
    var displayName: String
    var access: CalendarAccess
}

struct AuthorizedUser: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var displayName: String
    var telegramUserID: String
    var folderGrants: [FolderGrant] = []
    var calendarGrants: [CalendarGrant] = []
    var replyWithVoice: Bool = false

    var parsedTelegramUserID: Int64? {
        Int64(telegramUserID.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private enum CodingKeys: String, CodingKey {
        case id, displayName, telegramUserID, folderGrants, calendarGrants, replyWithVoice
    }

    init(
        id: UUID = UUID(),
        displayName: String,
        telegramUserID: String,
        folderGrants: [FolderGrant] = [],
        calendarGrants: [CalendarGrant] = [],
        replyWithVoice: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.telegramUserID = telegramUserID
        self.folderGrants = folderGrants
        self.calendarGrants = calendarGrants
        self.replyWithVoice = replyWithVoice
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        displayName = try container.decode(String.self, forKey: .displayName)
        telegramUserID = try container.decode(String.self, forKey: .telegramUserID)
        folderGrants = try container.decodeIfPresent([FolderGrant].self, forKey: .folderGrants) ?? []
        calendarGrants = try container.decodeIfPresent([CalendarGrant].self, forKey: .calendarGrants) ?? []
        replyWithVoice = try container.decodeIfPresent(Bool.self, forKey: .replyWithVoice) ?? false
    }
}

struct AppConfiguration: Codable, Equatable {
    var users: [AuthorizedUser] = []
    var codexExecutablePath: String = ""
    var model: String = ""
    var enableWebSearch: Bool = true
    var autoStartBotOnLaunch: Bool = false
    var discardPendingMessagesOnStart: Bool = true
    var maximumAttachmentMegabytes: Int = 20

    static let empty = AppConfiguration()

    func authorizedUser(telegramUserID: Int64, chatType: String) -> AuthorizedUser? {
        guard chatType == "private" else { return nil }
        return users.first { $0.parsedTelegramUserID == telegramUserID }
    }
}

struct BotIdentity: Equatable {
    var id: Int64
    var username: String
    var displayName: String
}

struct CodexModelOption: Codable, Equatable, Identifiable {
    var id: String
    var model: String
    var displayName: String
    var description: String
    var hidden: Bool
    var defaultReasoningEffort: String
    var isDefault: Bool

    var pickerLabel: String {
        isDefault ? "\(displayName) — recomendado" : displayName
    }
}

struct ConversationTurn: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var userText: String
    var assistantText: String
}

struct CodexSessionRecord: Codable, Equatable {
    var threadID: String
    var turnCount: Int
    var updatedAt: Date
}

struct CodexUserSessionState: Codable, Equatable {
    var activeSession: CodexSessionRecord?
}

struct CodexSessionContext: Equatable {
    var activeSession: CodexSessionRecord?
    var bootstrapHistory: [ConversationTurn]
}

struct NewSessionCommand {
    static func matches(_ text: String) -> Bool {
        let normalized = text.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "pt_BR")
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .trimmingCharacters(in: CharacterSet(charactersIn: "?!."))
        return ["nova sessao", "/nova_sessao", "/novasessao"].contains(normalized)
    }
}

struct TelegramBotCommand: Codable, Equatable {
    var command: String
    var description: String
}

enum BotCommandCatalog {
    static let menuCommands = [
        TelegramBotCommand(
            command: "ajuda",
            description: "Mostra comandos, exemplos e recursos"
        ),
        TelegramBotCommand(
            command: "calendarios",
            description: "Lista seus calendários autorizados"
        ),
        TelegramBotCommand(
            command: "nova_sessao",
            description: "Começa uma nova sessão do Codex"
        )
    ]

    static let helpText = """
    Comandos disponíveis:
    • /ajuda — mostra esta ajuda, exemplos e recursos (`/help` e `/start` também funcionam).
    • /calendarios — lista os calendários autorizados para você.
    • /nova_sessao — encerra o contexto atual; a próxima mensagem começa uma nova sessão do Codex.

    O Google Calendar também funciona em linguagem natural: você pode perguntar pelos compromissos, pedir para criar um evento ou excluir um evento pelo ID. Criações e exclusões exigem uma resposta separada no formato `CONFIRMAR código`.
    """

    static let codexInstructions = """
    Você está conversando com esta pessoa através do Assistente Codex no Telegram.
    A camada do bot oferece estes comandos, processados antes de uma solicitação chegar ao Codex:
    - /ajuda: mostra comandos, exemplos e recursos. /help e /start são atalhos equivalentes.
    - /calendarios: lista os calendários autorizados para o usuário.
    - /nova_sessao: encerra o contexto atual; a mensagem seguinte começa outra sessão do Codex.
    Operações de Google Calendar são pedidas em linguagem natural. Criar e excluir eventos exige depois `CONFIRMAR código`.
    Se a pessoa perguntar quais comandos, funções de bot ou recursos de calendário existem, explique exatamente esta lista e não invente outros comandos.
    """
}

enum BotStatus: Equatable {
    case stopped
    case starting
    case running(username: String)
    case error(String)

    var label: String {
        switch self {
        case .stopped: return "Parado"
        case .starting: return "Iniciando…"
        case .running(let username): return "Ativo como @\(username)"
        case .error(let message): return "Erro: \(message)"
        }
    }

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

struct PreparedTelegramMessage {
    let updateID: Int64
    let chatID: Int64
    let senderID: Int64
    let senderName: String
    let chatType: String
    let text: String?
    let attachment: TelegramAttachment?
}

struct TelegramAttachment {
    enum Kind {
        case document
        case image
        case voice
        case audio
    }

    let fileID: String
    let fileName: String
    let mimeType: String?
    let fileSize: Int?
    let kind: Kind
}

enum AuthorizationDecision: Equatable {
    case authorized(AuthorizedUser)
    case pairingCandidate
    case rejected
}

struct AuthorizationPolicy {
    static func decide(
        configuration: AppConfiguration,
        senderID: Int64,
        chatType: String,
        pairingCodeMatches: Bool
    ) -> AuthorizationDecision {
        guard chatType == "private" else { return .rejected }
        if let user = configuration.authorizedUser(
            telegramUserID: senderID,
            chatType: chatType
        ) {
            return .authorized(user)
        }
        return pairingCodeMatches ? .pairingCandidate : .rejected
    }
}

struct PairingCode {
    static func generate() -> String {
        String(Int.random(in: 10_000_000...99_999_999))
    }

    static func matches(messageText: String?, code: String) -> Bool {
        guard let messageText else { return false }
        let parts = messageText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
        guard parts.count == 2 else { return false }
        let command = parts[0]
            .split(separator: "@", maxSplits: 1)
            .first?
            .lowercased()
        if command == "/parear" {
            return parts[1] == Substring(code)
        }
        if command == "/start" {
            return parts[1] == Substring("parear_\(code)")
        }
        return false
    }
}

struct PairingDeepLink {
    static func makeURL(botUsername: String, code: String) -> URL? {
        let username = botUsername
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard !username.isEmpty, !code.isEmpty else { return nil }

        var components = URLComponents()
        components.scheme = "https"
        components.host = "t.me"
        components.path = "/\(username)"
        components.queryItems = [
            URLQueryItem(name: "start", value: "parear_\(code)")
        ]
        return components.url
    }
}

struct BotStartupNotification {
    static let message = "Estou no ar"

    static func recipientIDs(in configuration: AppConfiguration) -> [Int64] {
        var seen: Set<Int64> = []
        return configuration.users.compactMap { user in
            guard let telegramUserID = user.parsedTelegramUserID,
                  telegramUserID > 0,
                  seen.insert(telegramUserID).inserted else { return nil }
            return telegramUserID
        }
    }
}

struct BotHelpContent {
    static func isHelpRequest(_ text: String) -> Bool {
        let normalized = text.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "pt_BR")
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .trimmingCharacters(in: CharacterSet(charactersIn: "?!."))
        return [
            "/start", "/help", "/ajuda", "help", "ajuda", "como usar",
            "como funciona", "o que voce faz", "quais sao suas funcoes",
            "comandos", "quais comandos", "quais comandos voce suporta",
            "que comandos voce suporta", "quais sao os comandos"
        ].contains(normalized)
    }

    static func message(
        for user: AuthorizedUser,
        serviceAccountEmail: String? = nil
    ) -> String {
        let setupDetails: String
        if let serviceAccountEmail, !serviceAccountEmail.isEmpty {
            setupDetails = """
            Abra o Google Calendar: https://calendar.google.com/calendar/
            Compartilhe o calendário com: \(serviceAccountEmail)
            """
        } else {
            setupDetails = "Abra o Google Calendar: https://calendar.google.com/calendar/"
        }
        let calendarStatus: String
        if user.calendarGrants.isEmpty {
            calendarStatus = """
            Google Calendar ainda não está habilitado para você. O administrador pode compartilhar calendários com a service account no Google e liberar cada um como leitura ou leitura/escrita no aplicativo do Mac.

            \(setupDetails)
            """
        } else {
            let calendars = user.calendarGrants
                .map { "• \($0.displayName): \($0.access.title)" }
                .joined(separator: "\n")
            calendarStatus = """
            Seus calendários configurados:
            \(calendars)
            Você pode perguntar pela agenda em linguagem natural. Criações e exclusões sempre exigem uma confirmação separada.
            """
        }
        return """
        Posso pesquisar informações, responder texto ou áudio e trabalhar somente nas pastas que o administrador liberou para sua conta do Telegram.

        Também há suporte a Google Calendar:
        \(calendarStatus)

        Exemplos:
        • “Pesquise informações sobre…”
        • “Leia o documento anexado e resuma.”
        • “Quais são meus compromissos amanhã?”
        • “Marque Dentista amanhã às 14h no calendário Pessoal.”

        \(BotCommandCatalog.helpText)
        """
    }
}
