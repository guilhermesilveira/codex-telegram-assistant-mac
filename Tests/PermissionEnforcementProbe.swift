import Foundation
@testable import CodexTelegramAssistant

@main
enum PermissionEnforcementProbe {
    static func main() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("codex-telegram-probe-\(UUID().uuidString)", isDirectory: true)
        let read = root.appendingPathComponent("read", isDirectory: true)
        let write = root.appendingPathComponent("write", isDirectory: true)
        let denied = root.appendingPathComponent("denied", isDirectory: true)
        let run = root.appendingPathComponent("run", isDirectory: true)
        let codexHome = root.appendingPathComponent("codex-home", isDirectory: true)
        for directory in [read, write, denied, run, codexHome] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        defer { try? fileManager.removeItem(at: root) }

        try Data("readable".utf8).write(to: read.appendingPathComponent("input.txt"))
        try Data("secret".utf8).write(to: denied.appendingPathComponent("secret.txt"))
        let user = AuthorizedUser(
            displayName: "Probe",
            telegramUserID: "1",
            folderGrants: [
                FolderGrant(path: read.path, access: .read),
                FolderGrant(path: write.path, access: .write)
            ]
        )
        let config = try PermissionProfileBuilder.makeConfiguration(
            user: user,
            runDirectory: run
        )
        try Data(config.utf8).write(to: codexHome.appendingPathComponent("config.toml"))

        let codex = [
            "/Applications/ChatGPT.app/Contents/Resources/codex",
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex"
        ].first { fileManager.isExecutableFile(atPath: $0) }
        guard let codex else {
            print("OS sandbox probe skipped: Codex CLI not found")
            return
        }

        try expectSuccess(
            codex: codex,
            codexHome: codexHome,
            runDirectory: run,
            shellCommand: "/bin/cat \(quote(read.appendingPathComponent("input.txt").path)) >/dev/null",
            label: "read grant"
        )
        try expectFailure(
            codex: codex,
            codexHome: codexHome,
            runDirectory: run,
            shellCommand: "/usr/bin/touch \(quote(read.appendingPathComponent("blocked.txt").path))",
            label: "read-only write denial"
        )
        try expectSuccess(
            codex: codex,
            codexHome: codexHome,
            runDirectory: run,
            shellCommand: "/usr/bin/touch \(quote(write.appendingPathComponent("created.txt").path))",
            label: "write grant"
        )
        try expectFailure(
            codex: codex,
            codexHome: codexHome,
            runDirectory: run,
            shellCommand: "/bin/cat \(quote(denied.appendingPathComponent("secret.txt").path)) >/dev/null",
            label: "unconfigured read denial"
        )
        print("4 OS sandbox enforcement checks passed")
    }

    private static func run(
        codex: String,
        codexHome: URL,
        runDirectory: URL,
        shellCommand: String
    ) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: codex)
        process.arguments = [
            "sandbox",
            "-P", "telegram-user",
            "-C", runDirectory.path,
            "/bin/zsh", "-c", shellCommand
        ]
        var environment = ProcessInfo.processInfo.environment
        environment["CODEX_HOME"] = codexHome.path
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    private static func expectSuccess(
        codex: String,
        codexHome: URL,
        runDirectory: URL,
        shellCommand: String,
        label: String
    ) throws {
        let status = try run(
            codex: codex,
            codexHome: codexHome,
            runDirectory: runDirectory,
            shellCommand: shellCommand
        )
        guard status == 0 else { throw ProbeError.failed("\(label) should succeed, got \(status)") }
    }

    private static func expectFailure(
        codex: String,
        codexHome: URL,
        runDirectory: URL,
        shellCommand: String,
        label: String
    ) throws {
        let status = try run(
            codex: codex,
            codexHome: codexHome,
            runDirectory: runDirectory,
            shellCommand: shellCommand
        )
        guard status != 0 else { throw ProbeError.failed("\(label) should fail") }
    }

    private static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

private enum ProbeError: LocalizedError {
    case failed(String)
    var errorDescription: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}
