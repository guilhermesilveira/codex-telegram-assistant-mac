import Foundation

enum VoiceRendererError: LocalizedError {
    case toolUnavailable(String)
    case conversionFailed(String)

    var errorDescription: String? {
        switch self {
        case .toolUnavailable(let tool): return "Ferramenta de áudio não encontrada: \(tool)."
        case .conversionFailed(let details): return "Falha ao gerar áudio: \(details)"
        }
    }
}

final class VoiceRenderer {
    func render(text: String, in directory: URL) async throws -> URL {
        try await Task.detached(priority: .utility) {
            let say = "/usr/bin/say"
            guard FileManager.default.isExecutableFile(atPath: say) else {
                throw VoiceRendererError.toolUnavailable("say")
            }
            guard let ffmpeg = Self.findFFmpeg() else {
                throw VoiceRendererError.toolUnavailable("ffmpeg")
            }
            let aiff = directory.appendingPathComponent("response.aiff")
            let ogg = directory.appendingPathComponent("response.ogg")
            let spokenText = String(text.prefix(4_000))
            try Self.run(
                executable: say,
                arguments: ["-o", aiff.path, spokenText]
            )
            try Self.run(
                executable: ffmpeg,
                arguments: [
                    "-hide_banner", "-loglevel", "error", "-y",
                    "-i", aiff.path,
                    "-c:a", "libopus", "-b:a", "32k", "-application", "voip",
                    ogg.path
                ]
            )
            return ogg
        }.value
    }

    private static func findFFmpeg() -> String? {
        ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func run(executable: String, arguments: [String]) throws {
        let process = Process()
        let errorPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorPipe
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let details = String(data: data, encoding: .utf8) ?? "código \(process.terminationStatus)"
            throw VoiceRendererError.conversionFailed(String(details.suffix(1_000)))
        }
    }
}
