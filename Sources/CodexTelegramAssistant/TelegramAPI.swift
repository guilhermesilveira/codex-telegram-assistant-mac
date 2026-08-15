import Foundation

enum TelegramAPIError: LocalizedError {
    case invalidToken
    case invalidResponse
    case api(String)
    case fileTooLarge(Int)

    var errorDescription: String? {
        switch self {
        case .invalidToken:
            return "O token do Telegram não tem o formato esperado."
        case .invalidResponse:
            return "O Telegram devolveu uma resposta inválida."
        case .api(let message):
            return "Telegram: \(message)"
        case .fileTooLarge(let bytes):
            return "O anexo tem \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)), acima do limite configurado."
        }
    }
}

private struct TelegramEnvelope<Result: Decodable>: Decodable {
    let ok: Bool
    let result: Result?
    let description: String?
}

private struct TelegramUserDTO: Decodable {
    let id: Int64
    let isBot: Bool?
    let firstName: String?
    let lastName: String?
    let username: String?

    enum CodingKeys: String, CodingKey {
        case id, username
        case isBot = "is_bot"
        case firstName = "first_name"
        case lastName = "last_name"
    }

    var displayName: String {
        [firstName, lastName].compactMap { $0 }.joined(separator: " ")
    }
}

private struct TelegramChatDTO: Decodable {
    let id: Int64
    let type: String
}

private struct TelegramDocumentDTO: Decodable {
    let fileID: String
    let fileName: String?
    let mimeType: String?
    let fileSize: Int?

    enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case fileName = "file_name"
        case mimeType = "mime_type"
        case fileSize = "file_size"
    }
}

private struct TelegramPhotoDTO: Decodable {
    let fileID: String
    let fileSize: Int?
    let width: Int
    let height: Int

    enum CodingKeys: String, CodingKey {
        case width, height
        case fileID = "file_id"
        case fileSize = "file_size"
    }
}

private struct TelegramAudioDTO: Decodable {
    let fileID: String
    let fileName: String?
    let mimeType: String?
    let fileSize: Int?

    enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case fileName = "file_name"
        case mimeType = "mime_type"
        case fileSize = "file_size"
    }
}

private struct TelegramMessageDTO: Decodable {
    let messageID: Int64
    let from: TelegramUserDTO?
    let chat: TelegramChatDTO
    let text: String?
    let caption: String?
    let document: TelegramDocumentDTO?
    let photo: [TelegramPhotoDTO]?
    let voice: TelegramAudioDTO?
    let audio: TelegramAudioDTO?

    enum CodingKeys: String, CodingKey {
        case from, chat, text, caption, document, photo, voice, audio
        case messageID = "message_id"
    }
}

private struct TelegramUpdateDTO: Decodable {
    let updateID: Int64
    let message: TelegramMessageDTO?

    enum CodingKeys: String, CodingKey {
        case message
        case updateID = "update_id"
    }
}

private struct TelegramFileDTO: Decodable {
    let fileID: String
    let fileSize: Int?
    let filePath: String?

    enum CodingKeys: String, CodingKey {
        case fileID = "file_id"
        case fileSize = "file_size"
        case filePath = "file_path"
    }
}

actor TelegramAPI {
    private let token: String
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init(token: String, session: URLSession = .shared) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^\d{6,12}:[A-Za-z0-9_-]{20,}$"#
        guard trimmed.range(of: pattern, options: .regularExpression) != nil else {
            throw TelegramAPIError.invalidToken
        }
        self.token = trimmed
        self.session = session
        decoder = JSONDecoder()
        encoder = JSONEncoder()
    }

    func getMe() async throws -> BotIdentity {
        let user: TelegramUserDTO = try await call("getMe", body: EmptyBody())
        return BotIdentity(
            id: user.id,
            username: user.username ?? "sem_username",
            displayName: user.displayName
        )
    }

    func deleteWebhook(dropPendingUpdates: Bool) async throws {
        let _: Bool = try await call(
            "deleteWebhook",
            body: DeleteWebhookBody(dropPendingUpdates: dropPendingUpdates)
        )
    }

    func setCommands(_ commands: [TelegramBotCommand]) async throws {
        let _: Bool = try await call(
            "setMyCommands",
            body: SetMyCommandsBody(
                commands: commands,
                scope: BotCommandScopeAllPrivateChats()
            )
        )
    }

    func getUpdates(offset: Int64?, timeout: Int = 25) async throws -> [PreparedTelegramMessage] {
        let updates: [TelegramUpdateDTO] = try await call(
            "getUpdates",
            body: GetUpdatesBody(
                offset: offset,
                limit: 20,
                timeout: timeout,
                allowedUpdates: ["message"]
            ),
            requestTimeout: TimeInterval(timeout + 10)
        )
        return updates.compactMap(Self.prepare)
    }

    func sendMessage(chatID: Int64, text: String) async throws {
        for chunk in text.telegramChunks(maximumLength: 4000) {
            let _: TelegramMessageDTO = try await call(
                "sendMessage",
                body: SendMessageBody(chatID: chatID, text: chunk)
            )
        }
    }

    func sendTyping(chatID: Int64) async throws {
        let _: Bool = try await call(
            "sendChatAction",
            body: SendChatActionBody(chatID: chatID, action: "typing")
        )
    }

    func downloadAttachment(
        _ attachment: TelegramAttachment,
        into directory: URL,
        maximumBytes: Int
    ) async throws -> URL {
        if let size = attachment.fileSize, size > maximumBytes {
            throw TelegramAPIError.fileTooLarge(size)
        }
        let file: TelegramFileDTO = try await call(
            "getFile",
            body: GetFileBody(fileID: attachment.fileID)
        )
        if let size = file.fileSize, size > maximumBytes {
            throw TelegramAPIError.fileTooLarge(size)
        }
        guard let remotePath = file.filePath,
              let encodedPath = remotePath.addingPercentEncoding(
                withAllowedCharacters: .urlPathAllowed
              ),
              let url = URL(string: "https://api.telegram.org/file/bot\(token)/\(encodedPath)") else {
            throw TelegramAPIError.invalidResponse
        }
        let (temporaryURL, response) = try await session.download(from: url)
        try Self.validateHTTP(response)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let suggestedExtension = URL(fileURLWithPath: remotePath).pathExtension
        let fallbackExtension = URL(fileURLWithPath: attachment.fileName).pathExtension
        let ext = suggestedExtension.isEmpty ? fallbackExtension : suggestedExtension
        let localName = ext.isEmpty ? UUID().uuidString : "\(UUID().uuidString).\(ext)"
        let destination = directory.appendingPathComponent(localName)
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: destination.path
        )
        return destination
    }

    func sendVoice(chatID: Int64, fileURL: URL) async throws {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        body.appendMultipartField(name: "chat_id", value: String(chatID), boundary: boundary)
        let data = try Data(contentsOf: fileURL)
        body.appendMultipartFile(
            name: "voice",
            filename: fileURL.lastPathComponent,
            mimeType: "audio/ogg",
            data: data,
            boundary: boundary
        )
        body.append(Data("--\(boundary)--\r\n".utf8))

        var request = URLRequest(url: try endpoint("sendVoice"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )
        request.httpBody = body
        let (responseData, response) = try await session.data(for: request)
        try Self.validateHTTP(response)
        let envelope = try decoder.decode(
            TelegramEnvelope<TelegramMessageDTO>.self,
            from: responseData
        )
        guard envelope.ok else {
            throw TelegramAPIError.api(envelope.description ?? "falha ao enviar áudio")
        }
    }

    private func call<Body: Encodable, Result: Decodable>(
        _ method: String,
        body: Body,
        requestTimeout: TimeInterval = 45
    ) async throws -> Result {
        var request = URLRequest(url: try endpoint(method))
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        let (data, response) = try await session.data(for: request)
        try Self.validateHTTP(response)
        let envelope = try decoder.decode(TelegramEnvelope<Result>.self, from: data)
        guard envelope.ok, let result = envelope.result else {
            throw TelegramAPIError.api(envelope.description ?? "resposta sem resultado")
        }
        return result
    }

    private func endpoint(_ method: String) throws -> URL {
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/\(method)") else {
            throw TelegramAPIError.invalidToken
        }
        return url
    }

    private static func validateHTTP(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw TelegramAPIError.invalidResponse
        }
    }

    private static func prepare(_ update: TelegramUpdateDTO) -> PreparedTelegramMessage? {
        guard let message = update.message,
              let sender = message.from,
              sender.isBot != true else { return nil }

        let attachment: TelegramAttachment?
        if let document = message.document {
            let kind: TelegramAttachment.Kind = document.mimeType?.hasPrefix("image/") == true
                ? .image
                : .document
            attachment = TelegramAttachment(
                fileID: document.fileID,
                fileName: document.fileName ?? "documento",
                mimeType: document.mimeType,
                fileSize: document.fileSize,
                kind: kind
            )
        } else if let photo = message.photo?.max(by: {
            ($0.width * $0.height) < ($1.width * $1.height)
        }) {
            attachment = TelegramAttachment(
                fileID: photo.fileID,
                fileName: "foto.jpg",
                mimeType: "image/jpeg",
                fileSize: photo.fileSize,
                kind: .image
            )
        } else if let voice = message.voice {
            attachment = TelegramAttachment(
                fileID: voice.fileID,
                fileName: voice.fileName ?? "voz.oga",
                mimeType: voice.mimeType ?? "audio/ogg",
                fileSize: voice.fileSize,
                kind: .voice
            )
        } else if let audio = message.audio {
            attachment = TelegramAttachment(
                fileID: audio.fileID,
                fileName: audio.fileName ?? "audio",
                mimeType: audio.mimeType,
                fileSize: audio.fileSize,
                kind: .audio
            )
        } else {
            attachment = nil
        }

        return PreparedTelegramMessage(
            updateID: update.updateID,
            chatID: message.chat.id,
            senderID: sender.id,
            senderName: sender.displayName,
            chatType: message.chat.type,
            text: message.text ?? message.caption,
            attachment: attachment
        )
    }
}

private struct EmptyBody: Encodable {}

private struct DeleteWebhookBody: Encodable {
    let dropPendingUpdates: Bool
    enum CodingKeys: String, CodingKey { case dropPendingUpdates = "drop_pending_updates" }
}

private struct BotCommandScopeAllPrivateChats: Encodable {
    let type = "all_private_chats"
}

private struct SetMyCommandsBody: Encodable {
    let commands: [TelegramBotCommand]
    let scope: BotCommandScopeAllPrivateChats
}

private struct GetUpdatesBody: Encodable {
    let offset: Int64?
    let limit: Int
    let timeout: Int
    let allowedUpdates: [String]
    enum CodingKeys: String, CodingKey {
        case offset, limit, timeout
        case allowedUpdates = "allowed_updates"
    }
}

private struct SendMessageBody: Encodable {
    let chatID: Int64
    let text: String
    let disableWebPagePreview = true
    enum CodingKeys: String, CodingKey {
        case text
        case chatID = "chat_id"
        case disableWebPagePreview = "disable_web_page_preview"
    }
}

private struct SendChatActionBody: Encodable {
    let chatID: Int64
    let action: String
    enum CodingKeys: String, CodingKey { case action; case chatID = "chat_id" }
}

private struct GetFileBody: Encodable {
    let fileID: String
    enum CodingKeys: String, CodingKey { case fileID = "file_id" }
}

private extension String {
    func telegramChunks(maximumLength: Int) -> [String] {
        guard count > maximumLength else { return [self] }
        var result: [String] = []
        var remaining = self[...]
        while !remaining.isEmpty {
            let end = remaining.index(
                remaining.startIndex,
                offsetBy: min(maximumLength, remaining.count),
                limitedBy: remaining.endIndex
            ) ?? remaining.endIndex
            var split = end
            if end < remaining.endIndex,
               let newline = remaining[..<end].lastIndex(of: "\n"),
               remaining.distance(from: newline, to: end) < 500 {
                split = remaining.index(after: newline)
            }
            result.append(String(remaining[..<split]))
            remaining = remaining[split...]
        }
        return result
    }
}

private extension Data {
    mutating func appendMultipartField(name: String, value: String, boundary: String) {
        append(Data("--\(boundary)\r\n".utf8))
        append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
        append(Data("\(value)\r\n".utf8))
    }

    mutating func appendMultipartFile(
        name: String,
        filename: String,
        mimeType: String,
        data: Data,
        boundary: String
    ) {
        append(Data("--\(boundary)\r\n".utf8))
        append(Data("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n".utf8))
        append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        append(data)
        append(Data("\r\n".utf8))
    }
}
