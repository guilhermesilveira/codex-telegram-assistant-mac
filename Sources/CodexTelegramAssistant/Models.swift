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
        pairingEnabled: Bool
    ) -> AuthorizationDecision {
        guard chatType == "private" else { return .rejected }
        if let user = configuration.authorizedUser(
            telegramUserID: senderID,
            chatType: chatType
        ) {
            return .authorized(user)
        }
        return pairingEnabled ? .pairingCandidate : .rejected
    }
}
