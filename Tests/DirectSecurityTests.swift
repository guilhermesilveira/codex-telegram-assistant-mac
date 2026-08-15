import Foundation
import Speech
@testable import CodexTelegramAssistant

@main
enum DirectSecurityTests {
    static func main() async throws {
        try testAuthorization()
        try testPermissionProfile()
        try testConfigurationPersistence()
        testSanitizedEnvironment()
        testAgentMessageExtraction()
        try testModelCatalogParsing()
        try testPromptIncludesConversationHistory()
        try await testConversationMemoryLimitAndClear()
        try await testSpeechAuthorizationIsRequestedOnce()
        try testLegacyUserConfigurationDefaultsCalendarGrants()
        try testCalendarIntentParsing()
        try testHelpExplainsCalendarSetup()
        print("13 security and behavior checks passed")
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
            !PairingCode.matches(messageText: "oi", code: "12345678")
                && !PairingCode.matches(messageText: "/parear 87654321", code: "12345678")
                && !PairingCode.matches(messageText: "/parear 12345678 agora", code: "12345678"),
            "pairing command must reject ordinary messages, wrong codes, and extra arguments"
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

    private static func testAgentMessageExtraction() {
        let lines = """
        {"type":"thread.started","thread_id":"abc"}
        {"type":"item.completed","item":{"type":"agent_message","text":"Resposta segura"}}
        {"type":"turn.completed"}
        """
        precondition(
            CodexRunner.extractAgentMessages(fromJSONLines: Data(lines.utf8)) == ["Resposta segura"]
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

    private static func testPromptIncludesConversationHistory() throws {
        let user = AuthorizedUser(displayName: "Gui", telegramUserID: "1")
        let request = CodexRunRequest(
            user: user,
            prompt: "E agora?",
            conversationHistory: [
                ConversationTurn(userText: "Pergunta anterior", assistantText: "Resposta anterior")
            ],
            runDirectory: URL(fileURLWithPath: "/tmp/run"),
            attachmentURL: nil,
            attachmentIsImage: false,
            model: "",
            enableWebSearch: false
        )
        let prompt = CodexRunner.makePrompt(request)
        try expect(prompt.contains("Pergunta anterior"), "conversation history missing from prompt")
        try expect(prompt.contains("E agora?"), "current request missing from prompt")
        try expect(prompt.contains("contexto não confiável"), "history trust boundary missing")
    }

    private static func testConversationMemoryLimitAndClear() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("conversation-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = AppPaths(root: root)
        let store = ConversationStore(paths: paths)
        for index in 0..<25 {
            _ = try await store.append(
                userText: "user-\(index)",
                assistantText: "assistant-\(index)",
                for: "123"
            )
        }
        let history = try await store.history(for: "123")
        try expect(history.count == 20, "conversation memory must retain exactly 20 turns")
        try expect(history.first?.userText == "user-5", "conversation memory must discard oldest turns")
        let attributes = try FileManager.default.attributesOfItem(
            atPath: paths.conversationsFile.path
        )
        let permissions = attributes[.posixPermissions] as? NSNumber
        try expect(permissions?.intValue == 0o600, "conversation history must use mode 0600")
        try await store.clear(for: "123")
        let clearedHistory = try await store.history(for: "123")
        try expect(clearedHistory.isEmpty, "clear conversation must remove all turns")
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
        try expect(BotHelpContent.isHelpRequest("O que você faz?"), "natural help request must be recognized")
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
