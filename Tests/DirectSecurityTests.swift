import Foundation
import Speech
@testable import CodexTelegramAssistant

@main
enum DirectSecurityTests {
    static func main() async throws {
        try testAuthorization()
        try testPermissionProfile()
        try testConfigurationPersistence()
        try testLaunchAtLoginDefaultsOnAndPersistsChoice()
        testSanitizedEnvironment()
        try testCodexEventExtraction()
        try testModelCatalogParsing()
        try testPromptImportsLegacyConversationHistory()
        try await testPersistentSessionStoreAndReset()
        try await testSpeechAuthorizationIsRequestedOnce()
        try testLegacyUserConfigurationDefaultsCalendarGrants()
        try testCalendarIntentParsing()
        try testHelpExplainsCalendarSetup()
        try testCodexExecutableDiscovery()
        print("15 security and behavior checks passed")
    }

    private static func testAuthorization() throws {
        let user = AuthorizedUser(displayName: "Gui", telegramUserID: "123456789")
        let configuration = AppConfiguration(users: [user])
        try expect(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 123456789,
                chatType: "private",
                pairingCodeMatches: false
            ) == .authorized(user),
            "authorized private user must pass"
        )
        try expect(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 123456789,
                chatType: "group",
                pairingCodeMatches: true
            ) == .rejected,
            "groups must always be rejected"
        )
        try expect(
            AuthorizationPolicy.decide(
                configuration: .empty,
                senderID: 42,
                chatType: "private",
                pairingCodeMatches: true
            ) == .pairingCandidate,
            "pairing must accept a private candidate with the exact code"
        )
        try expect(
            AuthorizationPolicy.decide(
                configuration: .empty,
                senderID: 42,
                chatType: "private",
                pairingCodeMatches: false
            ) == .rejected,
            "pairing must reject an unknown user without the exact code"
        )
        try expect(
            PairingCode.matches(messageText: "/parear 12345678", code: "12345678"),
            "pairing command must accept the exact code"
        )
        try expect(
            PairingCode.matches(messageText: "/start parear_12345678", code: "12345678"),
            "pairing deep link must accept the exact start payload"
        )
        try expect(
            !PairingCode.matches(messageText: "oi", code: "12345678")
                && !PairingCode.matches(messageText: "/parear 87654321", code: "12345678")
                && !PairingCode.matches(messageText: "/parear 12345678 agora", code: "12345678")
                && !PairingCode.matches(messageText: "/start parear_87654321", code: "12345678"),
            "pairing must reject ordinary messages, wrong codes, and extra arguments"
        )
        try expect(
            PairingDeepLink.makeURL(
                botUsername: "@atlas_bot",
                code: "12345678"
            )?.absoluteString == "https://t.me/atlas_bot?start=parear_12345678",
            "pairing deep link must target the bot with the exact code"
        )
        let notificationConfiguration = AppConfiguration(users: [
            AuthorizedUser(displayName: "Um", telegramUserID: "123"),
            AuthorizedUser(displayName: "Duplicado", telegramUserID: "123"),
            AuthorizedUser(displayName: "Pendente", telegramUserID: ""),
            AuthorizedUser(displayName: "Zero", telegramUserID: "0"),
            AuthorizedUser(displayName: "Negativo", telegramUserID: "-10"),
            AuthorizedUser(displayName: "Dois", telegramUserID: "456")
        ])
        try expect(
            BotStartupNotification.recipientIDs(in: notificationConfiguration) == [123, 456],
            "startup notification must target unique valid authorized IDs"
        )
    }

    private static func testPermissionProfile() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let read = root.appendingPathComponent("reference", isDirectory: true)
        let write = root.appendingPathComponent("output", isDirectory: true)
        let run = root.appendingPathComponent("run", isDirectory: true)
        for directory in [read, write, run] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: root) }
        let user = AuthorizedUser(
            displayName: "Gui",
            telegramUserID: "1",
            folderGrants: [
                FolderGrant(path: read.path, access: .read),
                FolderGrant(path: write.path, access: .write)
            ]
        )
        let profile = try PermissionProfileBuilder.makeConfiguration(
            user: user,
            runDirectory: run
        )
        try expect(profile.contains("\":root\" = \"deny\""), "root must be denied")
        try expect(profile.contains("\"\(read.path)\" = \"read\""), "read grant missing")
        try expect(profile.contains("\"\(write.path)\" = \"write\""), "write grant missing")
        try expect(profile.contains("\"\(write.path)/.git\" = \"read\""), ".git must be protected")
        try expect(!profile.contains("danger-full-access"), "danger-full-access is forbidden")
    }

    private static func testSanitizedEnvironment() {
        setenv("TELEGRAM_BOT_TOKEN", "secret", 1)
        setenv("OPENAI_API_KEY", "secret", 1)
        let environment = CodexRunner.sanitizedEnvironment(
            codexHome: URL(fileURLWithPath: "/tmp/safe-codex-home")
        )
        precondition(environment["TELEGRAM_BOT_TOKEN"] == nil)
        precondition(environment["OPENAI_API_KEY"] == nil)
        precondition(environment["CODEX_HOME"] == "/tmp/safe-codex-home")
        unsetenv("TELEGRAM_BOT_TOKEN")
        unsetenv("OPENAI_API_KEY")
    }

    private static func testConfigurationPersistence() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("codex-config-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ConfigurationStore(paths: AppPaths(root: root))
        var first = AppConfiguration.empty
        first.users = [AuthorizedUser(displayName: "Primeiro", telegramUserID: "10")]
        try store.save(first)
        let loadedFirst = try store.load()
        try expect(loadedFirst == first, "first configuration save failed")
        var second = first
        second.users[0].displayName = "Atualizado"
        second.enableWebSearch = false
        try store.save(second)
        let loadedSecond = try store.load()
        try expect(loadedSecond == second, "atomic configuration replacement failed")
        let attributes = try FileManager.default.attributesOfItem(
            atPath: AppPaths(root: root).configurationFile.path
        )
        let permissions = attributes[.posixPermissions] as? NSNumber
        try expect(permissions?.intValue == 0o600, "configuration must use mode 0600")
    }

    private static func testLaunchAtLoginDefaultsOnAndPersistsChoice() throws {
        let suiteName = "LaunchAtLoginPreferenceTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw NSError(domain: "DirectSecurityTests", code: 1)
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try expect(
            LaunchAtLoginPreference.isEnabled(in: defaults),
            "launch at login must default to enabled"
        )
        LaunchAtLoginPreference.setEnabled(false, in: defaults)
        try expect(
            !LaunchAtLoginPreference.isEnabled(in: defaults),
            "disabled launch at login choice must persist"
        )
        LaunchAtLoginPreference.setEnabled(true, in: defaults)
        try expect(
            LaunchAtLoginPreference.isEnabled(in: defaults),
            "enabled launch at login choice must persist"
        )
    }

    private static func testCodexEventExtraction() throws {
        let threadID = "00000000-0000-0000-0000-000000000123"
        let lines = """
        {"type":"thread.started","thread_id":"\(threadID)"}
        {"type":"item.completed","item":{"type":"agent_message","text":"Resposta segura"}}
        {"type":"turn.completed"}
        """
        try expect(
            CodexRunner.extractAgentMessages(fromJSONLines: Data(lines.utf8)) == ["Resposta segura"],
            "agent response extraction failed"
        )
        try expect(
            CodexRunner.extractThreadID(fromJSONLines: Data(lines.utf8)) == threadID,
            "thread id extraction failed"
        )
        let compacted = """
        {"timestamp":"2026-08-15T00:00:00Z","type":"event_msg","payload":{"type":"context_compacted"}}
        """
        try expect(
            CodexRunner.containsContextCompactionEvent(inJSONLines: Data(compacted.utf8)),
            "context compaction event must be detected"
        )
    }

    private static func testModelCatalogParsing() throws {
        let response = """
        {"id":1,"result":{"data":[
          {"id":"gpt-current","model":"gpt-current","displayName":"GPT Current","description":"Atual","hidden":false,"defaultReasoningEffort":"medium","isDefault":true},
          {"id":"hidden","model":"hidden","displayName":"Hidden","description":"Oculto","hidden":true,"defaultReasoningEffort":"low","isDefault":false}
        ],"nextCursor":null}}
        """
        let models = try CodexModelCatalog.parseModelListResponse(Data(response.utf8))
        try expect(models.map(\.model) == ["gpt-current"], "hidden models must not be selectable")
        try expect(models.first?.pickerLabel.contains("recomendado") == true, "default model label missing")
    }

    private static func testPromptImportsLegacyConversationHistory() throws {
        let user = AuthorizedUser(displayName: "Gui", telegramUserID: "1")
        let request = CodexRunRequest(
            user: user,
            prompt: "E agora?",
            bootstrapHistory: [
                ConversationTurn(userText: "Pergunta anterior", assistantText: "Resposta anterior")
            ],
            sessionID: nil,
            persistSession: true,
            runDirectory: URL(fileURLWithPath: "/tmp/run"),
            attachmentURL: nil,
            attachmentIsImage: false,
            model: "",
            enableWebSearch: false
        )
        let prompt = CodexRunner.makePrompt(request)
        try expect(prompt.contains("Pergunta anterior"), "legacy conversation history missing from bootstrap prompt")
        try expect(prompt.contains("E agora?"), "current request missing from prompt")
        try expect(prompt.contains("contexto não confiável"), "history trust boundary missing")
        try expect(prompt.contains("/calendarios"), "Codex prompt must explain Telegram commands")
        try expect(prompt.contains("CONFIRMAR código"), "Codex prompt must explain Calendar confirmation")
    }

    private static func testPersistentSessionStoreAndReset() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("session-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = AppPaths(root: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let legacyTurns = (0..<25).map {
            ConversationTurn(userText: "user-\($0)", assistantText: "assistant-\($0)")
        }
        try JSONEncoder().encode(["123": legacyTurns]).write(
            to: paths.conversationsFile,
            options: [.atomic]
        )
        let store = CodexSessionStore(paths: paths)
        let firstContext = try await store.context(for: "123")
        try expect(firstContext.activeSession == nil, "legacy user must begin without a Codex session")
        try expect(firstContext.bootstrapHistory.count == 20, "legacy import must be limited to 20 turns")
        try expect(firstContext.bootstrapHistory.first?.userText == "user-5", "legacy import must retain the newest turns")

        let threadID = "00000000-0000-0000-0000-000000000123"
        let firstCount = try await store.recordTurn(threadID: threadID, for: "123")
        let secondCount = try await store.recordTurn(threadID: threadID, for: "123")
        try expect(firstCount == 1 && secondCount == 2, "turn count must follow the persistent Codex session")
        let resumed = try await store.context(for: "123")
        try expect(resumed.activeSession?.threadID == threadID, "persistent thread id must be loaded")
        try expect(resumed.bootstrapHistory.isEmpty, "legacy history must not be injected after session creation")
        let attributes = try FileManager.default.attributesOfItem(
            atPath: paths.codexSessionsFile.path
        )
        let permissions = attributes[.posixPermissions] as? NSNumber
        try expect(permissions?.intValue == 0o600, "session mapping must use mode 0600")
        try await store.startNewSession(for: "123")
        let reset = try await store.context(for: "123")
        try expect(reset.activeSession == nil, "new session command must detach the previous thread")
        try expect(reset.bootstrapHistory.isEmpty, "new session must not reimport legacy history")
        try expect(NewSessionCommand.matches("NOVA SESSÃO"), "plain new-session command missing")
        try expect(NewSessionCommand.matches("/nova_sessao"), "Telegram new-session command missing")
        try expect(!NewSessionCommand.matches("quero uma nova sessão amanhã"), "new-session command must require an exact match")
    }

    private static func testSpeechAuthorizationIsRequestedOnce() async throws {
        let counter = InvocationCounter()
        let gate = SpeechAuthorizationGate(
            statusProvider: { .notDetermined },
            authorizationRequester: {
                await counter.increment()
                try? await Task.sleep(nanoseconds: 25_000_000)
                return .authorized
            }
        )
        async let first = gate.resolve()
        async let second = gate.resolve()
        let statuses = await [first, second, gate.resolve()]
        try expect(
            statuses.allSatisfy { $0 == .authorized },
            "speech authorization result must be reused"
        )
        let requestCount = await counter.value
        try expect(requestCount == 1, "speech authorization must be requested only once")
    }

    private static func testLegacyUserConfigurationDefaultsCalendarGrants() throws {
        let legacy = """
        {"id":"00000000-0000-0000-0000-000000000001","displayName":"Legado","telegramUserID":"42","folderGrants":[],"replyWithVoice":false}
        """
        let user = try JSONDecoder().decode(AuthorizedUser.self, from: Data(legacy.utf8))
        try expect(user.calendarGrants.isEmpty, "legacy users must load without calendar grants")
    }

    private static func testCalendarIntentParsing() throws {
        let response = """
        ```json
        {"intent":"create","calendar":"Pessoal","title":"Dentista","start":"2026-08-20T14:00:00-03:00","end":"2026-08-20T15:00:00-03:00","eventID":null,"response":"Vou preparar."}
        ```
        """
        let intent = try CalendarIntentInterpreter.decode(response)
        try expect(intent.intent == .create, "calendar create intent not decoded")
        try expect(intent.calendar == "Pessoal", "calendar name not decoded")
        try expect(
            CalendarIntentInterpreter.mightContainCalendarIntent("Marque uma reunião amanhã"),
            "calendar heuristic must recognize natural Portuguese"
        )
    }

    private static func testHelpExplainsCalendarSetup() throws {
        try expect(BotHelpContent.isHelpRequest("/help"), "Telegram /help must be recognized")
        try expect(BotHelpContent.isHelpRequest("/start"), "Telegram /start must be recognized")
        try expect(BotHelpContent.isHelpRequest("O que você faz?"), "natural help request must be recognized")
        try expect(BotHelpContent.isHelpRequest("Quais comandos você suporta?"), "natural command-list request must be recognized")
        try expect(!BotHelpContent.isHelpRequest("Me ajuda a revisar este texto"), "ordinary tasks must not be intercepted as help")
        let user = AuthorizedUser(displayName: "Gui", telegramUserID: "1")
        let message = BotHelpContent.message(
            for: user,
            serviceAccountEmail: "atlas-calendar@example.iam.gserviceaccount.com"
        )
        try expect(message.contains("Google Calendar"), "help must advertise Google Calendar")
        try expect(message.contains("leitura ou leitura/escrita"), "help must explain calendar permissions")
        try expect(message.contains("https://calendar.google.com/calendar/"), "help must include a clickable Calendar link")
        try expect(message.contains("atlas-calendar@example.iam.gserviceaccount.com"), "help must include the sharing identity")
        try expect(message.contains("/nova_sessao"), "help must explain how to start a new Codex session")
        try expect(message.contains("/ajuda") && message.contains("/calendarios"), "help must list every primary Telegram command")
        let commands = BotCommandCatalog.menuCommands
        try expect(commands.map(\.command) == ["ajuda", "calendarios", "nova_sessao"], "Telegram command menu must match help")
        try expect(Set(commands.map(\.command)).count == commands.count, "Telegram menu commands must be unique")
        try expect(commands.allSatisfy {
            $0.command.range(of: #"^[a-z0-9_]{1,32}$"#, options: .regularExpression) != nil
                && !$0.description.isEmpty
                && $0.description.count <= 256
        }, "Telegram menu commands must satisfy Bot API constraints")
    }

    private static func testCodexExecutableDiscovery() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("codex-direct-discovery-\(UUID().uuidString)", isDirectory: true)
        let bundleDir = root.appendingPathComponent("bundle", isDirectory: true)
        let pathDir = root.appendingPathComponent("path-bin", isDirectory: true)
        try fileManager.createDirectory(at: bundleDir, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: pathDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }

        let bundleBin = bundleDir.appendingPathComponent("codex")
        let pathBin = pathDir.appendingPathComponent("codex")
        for url in [bundleBin, pathBin] {
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: url)
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        try expect(
            CodexRunner.discoverExecutable(
                configuredPath: "/nonexistent/codex",
                environment: ["PATH": pathDir.path],
                defaultCandidates: [bundleBin.path],
                fileManager: fileManager
            ) == bundleBin.path,
            "stale configured executable path must fall back to discovered binary"
        )
        try expect(
            CodexRunner.discoverExecutable(
                configuredPath: "",
                environment: ["PATH": pathDir.path],
                defaultCandidates: [],
                fileManager: fileManager
            ) == pathBin.path,
            "Codex discovery must fall back to PATH"
        )
        try expect(
            CodexRunner.discoverExecutable(
                configuredPath: bundleDir.path,
                environment: [:],
                defaultCandidates: [],
                fileManager: fileManager
            ) == nil,
            "directories must never be treated as Codex executables"
        )
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String
    ) throws {
        guard condition() else {
            throw NSError(
                domain: "DirectSecurityTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }
    }
}

private actor InvocationCounter {
    private var count = 0

    func increment() { count += 1 }
    var value: Int { count }
}
