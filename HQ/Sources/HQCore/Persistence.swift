import Foundation

/// Saves HQ's data as one JSON file, with a daily backup copy (the last 14 are kept).
public struct HQPersistence: Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// ~/Library/Application Support/HQ
    public static func defaultFolder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HQ", isDirectory: true)
    }

    public var fileURL: URL { folder.appendingPathComponent("hq.json") }
    var backupFolder: URL { folder.appendingPathComponent("Backups", isDirectory: true) }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Loads the saved data, or a fresh store with the five worlds when nothing is saved yet.
    public func load() throws -> HQData {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return .seeded() }
        let bytes = try Data(contentsOf: fileURL)
        return try HQPersistence.decoder().decode(HQData.self, from: bytes)
    }

    public func save(_ data: HQData, today: Day = Day(Date())) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bytes = try HQPersistence.encoder().encode(data)
        try bytes.write(to: fileURL, options: .atomic)
        try backUp(bytes, today: today)
    }

    private func backUp(_ bytes: Data, today: Day) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: backupFolder, withIntermediateDirectories: true)
        let todayFile = backupFolder.appendingPathComponent("hq-\(today.iso).json")
        if !fm.fileExists(atPath: todayFile.path) {
            try bytes.write(to: todayFile, options: .atomic)
        }
        let backups = try fm.contentsOfDirectory(atPath: backupFolder.path)
            .filter { $0.hasPrefix("hq-") && $0.hasSuffix(".json") }
            .sorted()
        for old in backups.dropLast(14) {
            try? fm.removeItem(at: backupFolder.appendingPathComponent(old))
        }
    }
}
