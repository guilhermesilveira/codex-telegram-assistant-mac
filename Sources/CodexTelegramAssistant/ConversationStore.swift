import Foundation

actor ConversationStore {
    static let maximumTurnsPerUser = 20

    private let paths: AppPaths
    private let fileManager: FileManager
    private var turnsByUser: [String: [ConversationTurn]]?

    init(paths: AppPaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
    }

    func history(for telegramUserID: String) throws -> [ConversationTurn] {
        try loadIfNeeded()
        return turnsByUser?[normalized(telegramUserID)] ?? []
    }

    @discardableResult
    func append(
        userText: String,
        assistantText: String,
        for telegramUserID: String
    ) throws -> Int {
        try loadIfNeeded()
        let key = normalized(telegramUserID)
        guard !key.isEmpty else { return 0 }
        var turns = turnsByUser?[key] ?? []
        turns.append(ConversationTurn(userText: userText, assistantText: assistantText))
        turns = Array(turns.suffix(Self.maximumTurnsPerUser))
        turnsByUser?[key] = turns
        try persist()
        return turns.count
    }

    func clear(for telegramUserID: String) throws {
        try loadIfNeeded()
        turnsByUser?.removeValue(forKey: normalized(telegramUserID))
        try persist()
    }

    func counts(for telegramUserIDs: [String]) throws -> [String: Int] {
        try loadIfNeeded()
        return Dictionary(uniqueKeysWithValues: telegramUserIDs.map {
            let key = normalized($0)
            return (key, turnsByUser?[key]?.count ?? 0)
        })
    }

    private func loadIfNeeded() throws {
        guard turnsByUser == nil else { return }
        guard fileManager.fileExists(atPath: paths.conversationsFile.path) else {
            turnsByUser = [:]
            return
        }
        let data = try Data(contentsOf: paths.conversationsFile)
        turnsByUser = try JSONDecoder().decode(
            [String: [ConversationTurn]].self,
            from: data
        )
    }

    private func persist() throws {
        try paths.createDirectories(fileManager: fileManager)
        let data = try JSONEncoder().encode(turnsByUser ?? [:])
        try data.write(to: paths.conversationsFile, options: [.atomic])
        try fileManager.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: paths.conversationsFile.path
        )
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
