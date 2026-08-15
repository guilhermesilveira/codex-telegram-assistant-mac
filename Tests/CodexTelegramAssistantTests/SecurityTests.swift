import Foundation
import XCTest
@testable import CodexTelegramAssistant

final class SecurityTests: XCTestCase {
    static let allTests = [
        ("testAuthorizationRequiresPrivateChatAndExactNumericID", testAuthorizationRequiresPrivateChatAndExactNumericID),
        ("testPairingOnlyAcceptsPrivateUnknownUserWhenEnabled", testPairingOnlyAcceptsPrivateUnknownUserWhenEnabled),
        ("testPermissionProfileDeniesRootAndSeparatesReadFromWrite", testPermissionProfileDeniesRootAndSeparatesReadFromWrite),
        ("testSanitizedEnvironmentNeverForwardsSecrets", testSanitizedEnvironmentNeverForwardsSecrets),
        ("testAgentMessageExtractionFromJSONLines", testAgentMessageExtractionFromJSONLines)
    ]

    func testAuthorizationRequiresPrivateChatAndExactNumericID() {
        let user = AuthorizedUser(displayName: "Gui", telegramUserID: "123456789")
        let configuration = AppConfiguration(users: [user])

        XCTAssertEqual(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 123456789,
                chatType: "private",
                pairingCodeMatches: false
            ),
            .authorized(user)
        )
        XCTAssertEqual(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 123456789,
                chatType: "group",
                pairingCodeMatches: true
            ),
            .rejected
        )
        XCTAssertEqual(
            AuthorizationPolicy.decide(
                configuration: configuration,
                senderID: 987654321,
                chatType: "private",
                pairingCodeMatches: false
            ),
            .rejected
        )
    }

    func testPairingOnlyAcceptsPrivateUnknownUserWhenEnabled() {
        XCTAssertEqual(
            AuthorizationPolicy.decide(
                configuration: .empty,
                senderID: 42,
                chatType: "private",
                pairingCodeMatches: true
            ),
            .pairingCandidate
        )
        XCTAssertEqual(
            AuthorizationPolicy.decide(
                configuration: .empty,
                senderID: 42,
                chatType: "private",
                pairingCodeMatches: false
            ),
            .rejected
        )
        XCTAssertTrue(PairingCode.matches(messageText: "/parear 12345678", code: "12345678"))
        XCTAssertFalse(PairingCode.matches(messageText: "oi", code: "12345678"))
        XCTAssertFalse(PairingCode.matches(messageText: "/parear 87654321", code: "12345678"))
    }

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

        XCTAssertTrue(profile.contains("\":root\" = \"deny\""))
        XCTAssertTrue(profile.contains("\"\(read.path)\" = \"read\""))
        XCTAssertTrue(profile.contains("\"\(write.path)\" = \"write\""))
        XCTAssertTrue(profile.contains("\"\(write.path)/.git\" = \"read\""))
        XCTAssertTrue(profile.contains("enabled = false"))
        XCTAssertFalse(profile.contains("danger-full-access"))
    }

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
        XCTAssertNil(environment["TELEGRAM_BOT_TOKEN"])
        XCTAssertNil(environment["OPENAI_API_KEY"])
        XCTAssertNil(environment["AWS_SECRET_ACCESS_KEY"])
        XCTAssertEqual(environment["CODEX_HOME"], "/tmp/safe-codex-home")
    }

    func testAgentMessageExtractionFromJSONLines() {
        let threadID = "00000000-0000-0000-0000-000000000123"
        let lines = """
        {"type":"thread.started","thread_id":"\(threadID)"}
        {"type":"item.completed","item":{"type":"agent_message","text":"Resposta segura"}}
        {"type":"turn.completed"}
        """
        XCTAssertEqual(
            CodexRunner.extractAgentMessages(fromJSONLines: Data(lines.utf8)),
            ["Resposta segura"]
        )
        XCTAssertEqual(CodexRunner.extractThreadID(fromJSONLines: Data(lines.utf8)), threadID)
        let compacted = """
        {"type":"event_msg","payload":{"type":"context_compacted"}}
        """
        XCTAssertTrue(CodexRunner.containsContextCompactionEvent(inJSONLines: Data(compacted.utf8)))
        XCTAssertTrue(NewSessionCommand.matches("NOVA SESSÃO"))
        XCTAssertTrue(NewSessionCommand.matches("/nova_sessao"))
    }
}
