import Foundation
import Testing
@testable import CodexTelegramAssistant

@Suite(.serialized)
struct SecurityTests {
    @Test
    func testAuthorizationRequiresPrivateChatAndExactNumericID() {
        let user = AuthorizedUser(displayName: "Gui", telegramUserID: "123456789")
        let configuration = AppConfiguration(users: [user])

        #expect(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 123456789,
                chatType: "private",
                pairingCodeMatches: false
            ) == .authorized(user)
        )
        #expect(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 123456789,
                chatType: "group",
                pairingCodeMatches: true
            ) == .rejected
        )
        #expect(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 987654321,
                chatType: "private",
                pairingCodeMatches: false
            ) == .rejected
        )
    }

    @Test
    func testPairingOnlyAcceptsPrivateUnknownUserWhenEnabled() {
        #expect(
            AuthorizationPolicy.decide(
                configuration: .empty,
                senderID: 42,
                chatType: "private",
                pairingCodeMatches: true
            ) == .pairingCandidate
        )
        #expect(
            AuthorizationPolicy.decide(
                configuration: .empty,
                senderID: 42,
                chatType: "private",
                pairingCodeMatches: false
            ) == .rejected
        )
        #expect(PairingCode.matches(messageText: "/parear 12345678", code: "12345678"))
        #expect(PairingCode.matches(messageText: "/start parear_12345678", code: "12345678"))
        #expect(PairingCode.matches(messageText: "/start@atlas_bot parear_12345678", code: "12345678"))
        #expect(!PairingCode.matches(messageText: "oi", code: "12345678"))
        #expect(!PairingCode.matches(messageText: "/parear 87654321", code: "12345678"))
        #expect(!PairingCode.matches(messageText: "/start parear_87654321", code: "12345678"))

        #expect(
            PairingDeepLink.makeURL(
                botUsername: "@atlas_bot",
                code: "12345678"
            )?.absoluteString == "https://t.me/atlas_bot?start=parear_12345678"
        )
    }

    @Test
    func testStartupNotificationTargetsOnlyUniqueValidAuthorizedIDs() {
        let configuration = AppConfiguration(users: [
            AuthorizedUser(displayName: "Um", telegramUserID: " 123 "),
            AuthorizedUser(displayName: "Duplicado", telegramUserID: "123"),
            AuthorizedUser(displayName: "Pendente", telegramUserID: ""),
            AuthorizedUser(displayName: "Inválido", telegramUserID: "abc"),
            AuthorizedUser(displayName: "Zero", telegramUserID: "0"),
            AuthorizedUser(displayName: "Negativo", telegramUserID: "-10"),
            AuthorizedUser(displayName: "Dois", telegramUserID: "456")
        ])

        #expect(BotStartupNotification.message == "Estou no ar")
        #expect(BotStartupNotification.recipientIDs(in: configuration) == [123, 456])
    }

    @Test
    func testPermissionProfileDeniesRootAndSeparatesReadFromWrite() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let read = root.appendingPathComponent("reference", isDirectory: true)
        let write = root.appendingPathComponent("output", isDirectory: true)
        let run = root.appendingPathComponent("run", isDirectory: true)
        for directory in [read, write, run] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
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

        #expect(profile.contains("\":root\" = \"deny\""))
        #expect(profile.contains("\"\(read.path)\" = \"read\""))
        #expect(profile.contains("\"\(write.path)\" = \"write\""))
        #expect(profile.contains("\"\(write.path)/.git\" = \"read\""))
        #expect(profile.contains("enabled = false"))
        #expect(!profile.contains("danger-full-access"))
    }

    @Test
    func testSanitizedEnvironmentNeverForwardsSecrets() {
        setenv("TELEGRAM_BOT_TOKEN", "secret", 1)
        setenv("OPENAI_API_KEY", "secret", 1)
        setenv("AWS_SECRET_ACCESS_KEY", "secret", 1)
        defer {
            unsetenv("TELEGRAM_BOT_TOKEN")
            unsetenv("OPENAI_API_KEY")
            unsetenv("AWS_SECRET_ACCESS_KEY")
        }
        let environment = CodexRunner.sanitizedEnvironment(
            codexHome: URL(fileURLWithPath: "/tmp/safe-codex-home")
        )
        #expect(environment["TELEGRAM_BOT_TOKEN"] == nil)
        #expect(environment["OPENAI_API_KEY"] == nil)
        #expect(environment["AWS_SECRET_ACCESS_KEY"] == nil)
        #expect(environment["CODEX_HOME"] == "/tmp/safe-codex-home")
    }

    @Test
    func testAgentMessageExtractionFromJSONLines() {
        let threadID = "00000000-0000-0000-0000-000000000123"
        let lines = """
        {"type":"thread.started","thread_id":"\(threadID)"}
        {"type":"item.completed","item":{"type":"agent_message","text":"Resposta segura"}}
        {"type":"turn.completed"}
        """
        #expect(
            CodexRunner.extractAgentMessages(fromJSONLines: Data(lines.utf8)) == ["Resposta segura"]
        )
        #expect(CodexRunner.extractThreadID(fromJSONLines: Data(lines.utf8)) == threadID)
        let compacted = """
        {"type":"event_msg","payload":{"type":"context_compacted"}}
        """
        #expect(CodexRunner.containsContextCompactionEvent(inJSONLines: Data(compacted.utf8)))
        #expect(NewSessionCommand.matches("NOVA SESSÃO"))
        #expect(NewSessionCommand.matches("/nova_sessao"))
    }

    @Test
    func testCodexExecutableDiscoveryPrefersValidConfiguredFallsBackToDefaultsAndPath() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("codex-discovery-\(UUID().uuidString)", isDirectory: true)
        let customDir = root.appendingPathComponent("custom", isDirectory: true)
        let bundleDir = root.appendingPathComponent("bundle", isDirectory: true)
        let pathDir = root.appendingPathComponent("path-bin", isDirectory: true)
        for directory in [customDir, bundleDir, pathDir] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        defer { try? fileManager.removeItem(at: root) }

        func makeExecutable(at url: URL) throws {
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: url)
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        let customBin = customDir.appendingPathComponent("codex")
        let bundleBin = bundleDir.appendingPathComponent("codex")
        let pathBin = pathDir.appendingPathComponent("codex")
        try makeExecutable(at: customBin)
        try makeExecutable(at: bundleBin)
        try makeExecutable(at: pathBin)

        #expect(
            CodexRunner.discoverExecutable(
                configuredPath: customBin.path,
                environment: ["PATH": pathDir.path],
                defaultCandidates: [bundleBin.path],
                fileManager: fileManager
            ) == customBin.path
        )
        #expect(
            CodexRunner.discoverExecutable(
                configuredPath: root.appendingPathComponent("missing/codex").path,
                environment: ["PATH": pathDir.path],
                defaultCandidates: [bundleBin.path],
                fileManager: fileManager
            ) == bundleBin.path
        )
        #expect(
            CodexRunner.discoverExecutable(
                configuredPath: "",
                environment: ["PATH": pathDir.path],
                defaultCandidates: [root.appendingPathComponent("absent/codex").path],
                fileManager: fileManager
            ) == pathBin.path
        )
        #expect(
            CodexRunner.discoverExecutable(
                configuredPath: customDir.path,
                environment: [:],
                defaultCandidates: [],
                fileManager: fileManager
            ) == nil
        )
        #expect(
            CodexRunner.defaultExecutableCandidates.contains(
                "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
            )
        )
    }
}
