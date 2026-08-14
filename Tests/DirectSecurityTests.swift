import Foundation
@testable import CodexTelegramAssistant

@main
enum DirectSecurityTests {
    static func main() throws {
        try testAuthorization()
        try testPermissionProfile()
        try testConfigurationPersistence()
        testSanitizedEnvironment()
        testAgentMessageExtraction()
        print("6 security checks passed")
    }

    private static func testAuthorization() throws {
        let user = AuthorizedUser(displayName: "Gui", telegramUserID: "123456789")
        let configuration = AppConfiguration(users: [user])
        try expect(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 123456789,
                chatType: "private",
                pairingEnabled: false
            ) == .authorized(user),
            "authorized private user must pass"
        )
        try expect(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 123456789,
                chatType: "group",
                pairingEnabled: true
            ) == .rejected,
            "groups must always be rejected"
        )
        try expect(
            AuthorizationPolicy.decide(
                configuration: .empty,
                senderID: 42,
                chatType: "private",
                pairingEnabled: true
            ) == .pairingCandidate,
            "pairing must accept one private candidate"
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
