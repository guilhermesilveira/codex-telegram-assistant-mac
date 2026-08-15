import Foundation
@testable import CodexTelegramAssistant

@main
enum CodexSessionLiveProbe {
    static func main() async throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("codex-session-live-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: root) }
        let paths = AppPaths(root: root.appendingPathComponent("app-data", isDirectory: true))
        let firstRun = root.appendingPathComponent("first", isDirectory: true)
        let secondRun = root.appendingPathComponent("second", isDirectory: true)
        let logger = EventLogger(fileURL: root.appendingPathComponent("probe.log"))
        let runner = CodexRunner(paths: paths, logger: logger)
        let user = AuthorizedUser(displayName: "Session Probe", telegramUserID: "1")
        let secret = "CONTEXTO-\(UUID().uuidString.uppercased())"

        let first = try await runner.run(
            CodexRunRequest(
                user: user,
                prompt: "Memorize exatamente este código para a próxima mensagem: \(secret). Responda somente SESSION_STARTED.",
                bootstrapHistory: [],
                sessionID: nil,
                persistSession: true,
                runDirectory: firstRun,
                attachmentURL: nil,
                attachmentIsImage: false,
                model: "",
                enableWebSearch: false
            ),
            configuredExecutablePath: ""
        ) { _ in }
        guard let sessionID = first.sessionID else {
            throw SessionProbeError.failed("A primeira execução não retornou thread_id.")
        }

        let second = try await runner.run(
            CodexRunRequest(
                user: user,
                prompt: "Qual foi o código exato que pedi para memorizar? Responda somente com o código.",
                bootstrapHistory: [],
                sessionID: sessionID,
                persistSession: true,
                runDirectory: secondRun,
                attachmentURL: nil,
                attachmentIsImage: false,
                model: "",
                enableWebSearch: false
            ),
            configuredExecutablePath: ""
        ) { _ in }

        guard second.sessionID == sessionID else {
            throw SessionProbeError.failed("A retomada trocou o thread_id.")
        }
        guard second.response.trimmingCharacters(in: .whitespacesAndNewlines) == secret else {
            throw SessionProbeError.failed("A sessão retomada não preservou o contexto.")
        }
        print("persistent Codex session resume probe passed")
    }
}

private enum SessionProbeError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}
