import Foundation

enum CodexModelCatalogError: LocalizedError {
    case executableNotFound
    case timedOut
    case invalidResponse
    case failed(Int32, String)

    var errorDescription: String? {
        switch self {
        case .executableNotFound:
            return "Codex CLI não encontrado."
        case .timedOut:
            return "A consulta de modelos do Codex excedeu 15 segundos."
        case .invalidResponse:
            return "O Codex retornou uma lista de modelos inválida."
        case .failed(let status, let message):
            return "Não foi possível consultar os modelos (código \(status)): \(message)"
        }
    }
}

final class CodexModelCatalog {
    private let runner: CodexRunner

    init(runner: CodexRunner) {
        self.runner = runner
    }

    func discover(configuredExecutablePath: String) async throws -> [CodexModelOption] {
        guard let executable = runner.discoverExecutable(
            configuredPath: configuredExecutablePath
        ) else {
            throw CodexModelCatalogError.executableNotFound
        }
        return try await Task.detached(priority: .utility) {
            try Self.discoverBlocking(executable: executable)
        }.value
    }

    static func parseModelListResponse(_ data: Data) throws -> [CodexModelOption] {
        struct Envelope: Decodable {
            struct Result: Decodable { let data: [CodexModelOption] }
            let result: Result
        }
        let response = try JSONDecoder().decode(Envelope.self, from: data)
        return response.result.data.filter { !$0.hidden }
    }

    private static func discoverBlocking(executable: String) throws -> [CodexModelOption] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["app-server", "--stdio"]
        let codexHome = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex", isDirectory: true)
        process.environment = CodexRunner.sanitizedEnvironment(codexHome: codexHome)

        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors

        let collector = AppServerResponseCollector(responseID: 1)
        let errorBuffer = CatalogDataBuffer(limit: 64 * 1_024)
        output.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty { collector.append(chunk) }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty { errorBuffer.append(chunk) }
        }

        try process.run()
        let requests = """
        {"method":"initialize","id":0,"params":{"clientInfo":{"name":"codex_telegram_assistant","title":"Codex Telegram Assistant","version":"1.2.0"}}}
        {"method":"model/list","id":1,"params":{"limit":100,"includeHidden":false}}

        """
        input.fileHandleForWriting.write(Data(requests.utf8))

        let response = collector.wait(timeout: 15)
        if process.isRunning { process.terminate() }
        try? input.fileHandleForWriting.close()
        process.waitUntilExit()
        output.fileHandleForReading.readabilityHandler = nil
        errors.fileHandleForReading.readabilityHandler = nil

        guard let response else {
            if process.terminationStatus != 0,
               process.terminationReason == .exit {
                let message = String(data: errorBuffer.value, encoding: .utf8) ?? "erro sem detalhes"
                throw CodexModelCatalogError.failed(
                    process.terminationStatus,
                    String(message.suffix(1_000))
                )
            }
            throw CodexModelCatalogError.timedOut
        }
        do {
            return try parseModelListResponse(response)
        } catch {
            throw CodexModelCatalogError.invalidResponse
        }
    }
}

private final class AppServerResponseCollector {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private let responseID: Int
    private var pending = Data()
    private var response: Data?

    init(responseID: Int) {
        self.responseID = responseID
    }

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard response == nil else { return }
        pending.append(data)
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = Data(pending[..<newline])
            pending.removeSubrange(...newline)
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  (object["id"] as? NSNumber)?.intValue == responseID else { continue }
            response = line
            semaphore.signal()
            return
        }
    }

    func wait(timeout: TimeInterval) -> Data? {
        _ = semaphore.wait(timeout: .now() + timeout)
        lock.lock()
        defer { lock.unlock() }
        return response
    }
}

private final class CatalogDataBuffer {
    private let lock = NSLock()
    private var storage = Data()
    private let limit: Int

    init(limit: Int) { self.limit = limit }

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard storage.count < limit else { return }
        storage.append(data.prefix(limit - storage.count))
    }

    var value: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
