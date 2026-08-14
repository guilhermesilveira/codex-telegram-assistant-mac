import Foundation
import Speech

enum SpeechTranscriberError: LocalizedError {
    case permissionDenied
    case unavailable
    case noTranscript
    case recognition(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Permissão de reconhecimento de voz não concedida no macOS."
        case .unavailable:
            return "O reconhecimento de voz em português não está disponível neste Mac."
        case .noTranscript:
            return "Não consegui entender o áudio."
        case .recognition(let message):
            return "Falha ao transcrever o áudio: \(message)"
        }
    }
}

final class SpeechTranscriber {
    private let lock = NSLock()
    private var tasks: [UUID: SFSpeechRecognitionTask] = [:]
    private let authorizationGate = SpeechAuthorizationGate()

    func transcribe(fileURL: URL) async throws -> String {
        let status = await authorizationGate.resolve()
        guard status == .authorized else {
            throw SpeechTranscriberError.permissionDenied
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt_BR")),
              recognizer.isAvailable else {
            throw SpeechTranscriberError.unavailable
        }

        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        request.shouldReportPartialResults = false
        let taskID = UUID()
        return try await withCheckedThrowingContinuation { continuation in
            let completion = OneShotCompletion<String>(continuation)
            let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                if let error {
                    completion.resume(
                        throwing: SpeechTranscriberError.recognition(error.localizedDescription)
                    )
                    self?.removeTask(taskID)
                    return
                }
                guard let result, result.isFinal else { return }
                let transcript = result.bestTranscription.formattedString
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if transcript.isEmpty {
                    completion.resume(throwing: SpeechTranscriberError.noTranscript)
                } else {
                    completion.resume(returning: transcript)
                }
                self?.removeTask(taskID)
            }
            lock.lock()
            tasks[taskID] = task
            lock.unlock()
        }
    }

    private func removeTask(_ id: UUID) {
        lock.lock()
        tasks.removeValue(forKey: id)
        lock.unlock()
    }
}

actor SpeechAuthorizationGate {
    typealias StatusProvider = () -> SFSpeechRecognizerAuthorizationStatus
    typealias AuthorizationRequester = () async -> SFSpeechRecognizerAuthorizationStatus

    private let statusProvider: StatusProvider
    private let authorizationRequester: AuthorizationRequester
    private var pendingRequest: Task<SFSpeechRecognizerAuthorizationStatus, Never>?
    private var resolvedRequestStatus: SFSpeechRecognizerAuthorizationStatus?

    init(
        statusProvider: @escaping StatusProvider = {
            SFSpeechRecognizer.authorizationStatus()
        },
        authorizationRequester: @escaping AuthorizationRequester = {
            await SpeechAuthorizationGate.requestSystemAuthorization()
        }
    ) {
        self.statusProvider = statusProvider
        self.authorizationRequester = authorizationRequester
    }

    func resolve() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = statusProvider()
        guard current == .notDetermined else { return current }
        if let resolvedRequestStatus { return resolvedRequestStatus }

        if let pendingRequest {
            return await pendingRequest.value
        }
        let requester = authorizationRequester
        let request = Task { await requester() }
        pendingRequest = request
        let status = await request.value
        pendingRequest = nil
        resolvedRequestStatus = status
        return status
    }

    private static func requestSystemAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
}

private final class OneShotCompletion<Value> {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?

    init(_ continuation: CheckedContinuation<Value, Error>) {
        self.continuation = continuation
    }

    func resume(returning value: Value) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }

    func resume(throwing error: Error) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(throwing: error)
    }
}
