import Foundation

final class EventLogger {
    private let fileURL: URL
    private let queue = DispatchQueue(label: "codex-telegram.event-logger")
    private let formatter: ISO8601DateFormatter

    init(fileURL: URL) {
        self.fileURL = fileURL
        formatter = ISO8601DateFormatter()
    }

    func log(_ message: String) {
        let safe = message
            .replacingOccurrences(
                of: #"\b\d{8,12}:[A-Za-z0-9_-]{20,}\b"#,
                with: "[TOKEN REDACTED]",
                options: .regularExpression
            )
            .replacingOccurrences(of: "\n", with: " ")
        let line = "\(formatter.string(from: Date())) \(safe)\n"
        queue.async { [fileURL] in
            do {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
                if !FileManager.default.fileExists(atPath: fileURL.path) {
                    FileManager.default.createFile(atPath: fileURL.path, contents: nil)
                    try FileManager.default.setAttributes(
                        [.posixPermissions: 0o600],
                        ofItemAtPath: fileURL.path
                    )
                }
                let handle = try FileHandle(forWritingTo: fileURL)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(line.utf8))
                try handle.close()
            } catch {
                // Logging must never take the bot down.
            }
        }
    }
}
