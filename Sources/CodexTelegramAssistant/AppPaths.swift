import Foundation

struct AppPaths {
    let root: URL

    init(root: URL) {
        self.root = root
    }

    init(fileManager: FileManager = .default) {
        let base = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
        root = base.appendingPathComponent(
            "Codex Telegram Assistant",
            isDirectory: true
        )
    }

    var configurationFile: URL { root.appendingPathComponent("config.json") }
    var runtimeStateFile: URL { root.appendingPathComponent("runtime-state.json") }
    var conversationsFile: URL { root.appendingPathComponent("conversations.json") }
    var codexHome: URL { root.appendingPathComponent("CodexHome", isDirectory: true) }
    var runs: URL { root.appendingPathComponent("Runs", isDirectory: true) }
    var inbox: URL { root.appendingPathComponent("Inbox", isDirectory: true) }
    var logFile: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("Codex Telegram Assistant.log")
    }

    func createDirectories(fileManager: FileManager = .default) throws {
        for directory in [root, codexHome, runs, inbox] {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
    }
}
