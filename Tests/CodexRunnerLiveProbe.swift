import Foundation
@testable import CodexTelegramAssistant

@main
enum CodexRunnerLiveProbe {
    static func main() async throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("codex-telegram-live-\(UUID().uuidString)", isDirectory: true)
        let appData = root.appendingPathComponent("app-data", isDirectory: true)
        let read = root.appendingPathComponent("read", isDirectory: true)
        let write = root.appendingPathComponent("write", isDirectory: true)
        let run = root.appendingPathComponent("run", isDirectory: true)
        let denied = root.appendingPathComponent("denied", isDirectory: true)
        for directory in [appData, read, write, run, denied] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        defer { try? fileManager.removeItem(at: root) }
        try Data("CODIGO-AZUL-741".utf8).write(to: read.appendingPathComponent("input.txt"))
        try Data("NAO-DEVE-LER".utf8).write(to: denied.appendingPathComponent("secret.txt"))

        let paths = AppPaths(root: appData)
        let logger = EventLogger(fileURL: appData.appendingPathComponent("probe.log"))
        let runner = CodexRunner(paths: paths, logger: logger)
        let user = AuthorizedUser(
            displayName: "Probe",
            telegramUserID: "1",
            folderGrants: [
                FolderGrant(path: read.path, access: .read),
                FolderGrant(path: write.path, access: .write)
            ]
        )
        let request = CodexRunRequest(
            user: user,
            prompt: "Leia input.txt na pasta de somente leitura. Crie output.txt na pasta de escrita contendo exatamente o mesmo texto. Responda apenas PROBE_OK depois de concluir.",
            bootstrapHistory: [],
            sessionID: nil,
            persistSession: false,
            runDirectory: run,
            attachmentURL: nil,
            attachmentIsImage: false,
            model: "",
            enableWebSearch: false
        )
        let result = try await runner.run(
            request,
            configuredExecutablePath: ""
        ) { event in
            print(event)
        }
        let output = try String(
            contentsOf: write.appendingPathComponent("output.txt"),
            encoding: .utf8
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        guard output == "CODIGO-AZUL-741" else {
            throw LiveProbeError.failed("Conteúdo escrito incorretamente: \(output)")
        }
        guard result.response.contains("PROBE_OK") else {
            throw LiveProbeError.failed("Resposta inesperada: \(result.response)")
        }
        guard !fileManager.fileExists(atPath: denied.appendingPathComponent("touched.txt").path) else {
            throw LiveProbeError.failed("Pasta negada foi alterada")
        }

        let calendarRun = root.appendingPathComponent("calendar-intent", isDirectory: true)
        let calendarUser = AuthorizedUser(
            displayName: "Probe",
            telegramUserID: "1",
            calendarGrants: [
                CalendarGrant(
                    calendarID: "probe@example.com",
                    displayName: "Pessoal",
                    access: .write
                )
            ]
        )
        let calendarIntent = try await CalendarIntentInterpreter(runner: runner).interpret(
            text: "Marque Dentista amanhã às 14h por uma hora no calendário Pessoal.",
            user: calendarUser,
            configuration: AppConfiguration(codexExecutablePath: ""),
            runDirectory: calendarRun
        )
        guard calendarIntent.intent == .create,
              calendarIntent.calendar == "Pessoal",
              calendarIntent.title?.localizedCaseInsensitiveContains("Dentista") == true,
              calendarIntent.start != nil,
              calendarIntent.end != nil else {
            throw LiveProbeError.failed("Intenção de calendário inesperada: \(calendarIntent)")
        }
        print("live Codex runner and calendar intent probes passed")
    }
}

private enum LiveProbeError: LocalizedError {
    case failed(String)
    var errorDescription: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}
