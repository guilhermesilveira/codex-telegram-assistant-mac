import Foundation

enum CodexSessionStoreError: LocalizedError {
    case invalidThreadID

    var errorDescription: String? {
        switch self {
        case .invalidThreadID:
            return "O Codex retornou um identificador de sessão inválido."
        }
    }
}

actor CodexSessionStore {
    static let maximumLegacyTurnsPerUser = 20

    private let paths: AppPaths
    private let fileManager: FileManager
    private var statesByUser: [String: CodexUserSessionState]?
    private var legacyTurnsByUser: [String: [ConversationTurn]]?

    init(paths: AppPaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
    }

    func context(for telegramUserID: String) throws -> CodexSessionContext {
        try loadStatesIfNeeded()
        let key = normalized(telegramUserID)
        guard !key.isEmpty else {
            return CodexSessionContext(activeSession: nil, bootstrapHistory: [])
        }
        if let state = statesByUser?[key] {
            return CodexSessionContext(
                activeSession: state.activeSession,
                bootstrapHistory: []
            )
        }
        try loadLegacyTurnsIfNeeded()
        return CodexSessionContext(
            activeSession: nil,
            bootstrapHistory: Array(
                (legacyTurnsByUser?[key] ?? []).suffix(Self.maximumLegacyTurnsPerUser)
            )
        )
    }

    @discardableResult
    func recordTurn(
        threadID: String,
        for telegramUserID: String
    ) throws -> Int {
        guard UUID(uuidString: threadID) != nil else {
            throw CodexSessionStoreError.invalidThreadID
        }
        try loadStatesIfNeeded()
        let key = normalized(telegramUserID)
        guard !key.isEmpty else { return 0 }
        let previous = statesByUser?[key]?.activeSession
        let turnCount = previous?.threadID == threadID
            ? (previous?.turnCount ?? 0) + 1
            : 1
        statesByUser?[key] = CodexUserSessionState(
            activeSession: CodexSessionRecord(
                threadID: threadID,
                turnCount: turnCount,
                updatedAt: Date()
            )
        )
        try persist()
        return turnCount
    }

    func startNewSession(for telegramUserID: String) throws {
        try loadStatesIfNeeded()
        let key = normalized(telegramUserID)
        guard !key.isEmpty else { return }
        statesByUser?[key] = CodexUserSessionState(activeSession: nil)
        try persist()
    }

    func counts(for telegramUserIDs: [String]) throws -> [String: Int] {
        try loadStatesIfNeeded()
        return Dictionary(uniqueKeysWithValues: telegramUserIDs.map {
            let key = normalized($0)
            return (key, statesByUser?[key]?.activeSession?.turnCount ?? 0)
        })
    }

    private func loadStatesIfNeeded() throws {
        guard statesByUser == nil else { return }
        guard fileManager.fileExists(atPath: paths.codexSessionsFile.path) else {
            statesByUser = [:]
            return
        }
        let data = try Data(contentsOf: paths.codexSessionsFile)
        statesByUser = try JSONDecoder().decode(
            [String: CodexUserSessionState].self,
            from: data
        )
    }

    private func loadLegacyTurnsIfNeeded() throws {
        guard legacyTurnsByUser == nil else { return }
        guard fileManager.fileExists(atPath: paths.conversationsFile.path) else {
            legacyTurnsByUser = [:]
            return
        }
        let data = try Data(contentsOf: paths.conversationsFile)
        legacyTurnsByUser = try JSONDecoder().decode(
            [String: [ConversationTurn]].self,
            from: data
        )
    }

    private func persist() throws {
        try paths.createDirectories(fileManager: fileManager)
        let data = try JSONEncoder().encode(statesByUser ?? [:])
        try data.write(to: paths.codexSessionsFile, options: [.atomic])
        try fileManager.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: paths.codexSessionsFile.path
        )
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
