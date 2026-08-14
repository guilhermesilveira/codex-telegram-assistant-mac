import Foundation

final class ConfigurationStore {
    private let paths: AppPaths
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(paths: AppPaths, fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        decoder = JSONDecoder()
    }

    func load() throws -> AppConfiguration {
        try paths.createDirectories(fileManager: fileManager)
        guard fileManager.fileExists(atPath: paths.configurationFile.path) else {
            return .empty
        }
        return try decoder.decode(
            AppConfiguration.self,
            from: Data(contentsOf: paths.configurationFile)
        )
    }

    func save(_ configuration: AppConfiguration) throws {
        try paths.createDirectories(fileManager: fileManager)
        let data = try encoder.encode(configuration)
        let temporary = paths.configurationFile
            .deletingLastPathComponent()
            .appendingPathComponent("config.json.tmp")
        try data.write(to: temporary, options: [.atomic])
        try fileManager.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: temporary.path
        )
        if fileManager.fileExists(atPath: paths.configurationFile.path) {
            _ = try fileManager.replaceItemAt(
                paths.configurationFile,
                withItemAt: temporary
            )
        } else {
            try fileManager.moveItem(at: temporary, to: paths.configurationFile)
        }
    }
}
