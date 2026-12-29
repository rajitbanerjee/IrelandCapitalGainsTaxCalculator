import Foundation

/// Everything the app persists. Saved as JSON in ~/Library/Application Support/IrelandCapitalGainsTaxCalculator/.
public struct AppData: Codable, Sendable {
    public var transactions: [Transaction] = []
    public var treatments: [String: TaxTreatment] = [:]
    /// Keyed by tax year as a string.
    public var payments: [String: Payment] = [:]
    public var settings: TaxSettings = .irishDefault
    public var fx = FXCache()
    public var nextSeq = 0

    public init() {}

    /// Adds transactions not already present (matched by de-duplication key). Returns (added, duplicates).
    @discardableResult
    public mutating func merge(_ result: ImportResult) -> (added: Int, duplicates: Int) {
        var existing = Set(transactions.map(\.id))
        var added = 0, dups = 0
        for var t in result.transactions {
            if existing.contains(t.id) { dups += 1; continue }
            t.seq = nextSeq; nextSeq += 1
            transactions.append(t); existing.insert(t.id); added += 1
        }
        for (isin, tr) in result.treatments where treatments[isin] == nil { treatments[isin] = tr }
        return (added, dups)
    }

    public func report() -> Report {
        CGTCalculator.compute(transactions: transactions, treatments: treatments, settings: settings,
                              fx: fx, payments: payments)
    }
}

public enum DataStore {
    /// Built-in location: ~/Library/Application Support/IrelandCapitalGainsTaxCalculator
    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("IrelandCapitalGainsTaxCalculator", isDirectory: true)
        // One-time move from the folder used by early builds.
        let legacy = base.appendingPathComponent("IrishCGT", isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) && fm.fileExists(atPath: legacy.path) {
            try? fm.moveItem(at: legacy, to: dir)
        }
        return dir
    }

    /// Small pointer file in the default directory that records a user-chosen data folder.
    /// Shared by the app and the CLI.
    static var locationFile: URL { defaultDirectory.appendingPathComponent("data-folder-location.txt") }

    /// User-chosen data folder (e.g. a cloud-synced folder), or nil for the default.
    public static var customDirectory: URL? {
        guard let s = try? String(contentsOf: locationFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return URL(fileURLWithPath: s, isDirectory: true)
    }

    public static func setCustomDirectory(_ url: URL?) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: defaultDirectory, withIntermediateDirectories: true)
        if let url {
            try url.standardizedFileURL.path.write(to: locationFile, atomically: true, encoding: .utf8)
        } else if fm.fileExists(atPath: locationFile.path) {
            try fm.removeItem(at: locationFile)
        }
    }

    public static var directory: URL {
        if let o = ProcessInfo.processInfo.environment["CGT_DATA_DIR"], !o.isEmpty {
            return URL(fileURLWithPath: o, isDirectory: true)
        }
        return customDirectory ?? defaultDirectory
    }

    public static func dataFile(in dir: URL) -> URL { dir.appendingPathComponent("data.json") }

    /// Modification date of the data file (used to notice changes made by sync or another Mac).
    public static var modificationDate: Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    /// Reads a data file without making it current (to preview a folder before switching).
    public static func peek(_ dir: URL) -> AppData? {
        guard let d = try? Data(contentsOf: dataFile(in: dir)) else { return nil }
        return try? JSONDecoder.cgt.decode(AppData.self, from: d)
    }

    public static var file: URL { dataFile(in: directory) }
    static var backups: URL { directory.appendingPathComponent("Backups", isDirectory: true) }

    public static func load() throws -> AppData {
        guard FileManager.default.fileExists(atPath: file.path) else { return AppData() }
        let data = try Data(contentsOf: file)
        return try JSONDecoder.cgt.decode(AppData.self, from: data)
    }

    public static func save(_ app: AppData) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder.cgt.encode(app)
        try data.write(to: file, options: .atomic)
    }

    /// Copies the current data file into Backups/ (keeps the newest 30).
    public static func backup() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: file.path) else { return }
        try? fm.createDirectory(at: backups, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
        let dest = backups.appendingPathComponent("data-\(f.string(from: Date())).json")
        try? fm.copyItem(at: file, to: dest)
        if let items = try? fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
            .filter({ $0.pathExtension == "json" }).sorted(by: { $0.lastPathComponent > $1.lastPathComponent }),
           items.count > 30 {
            for old in items.dropFirst(30) { try? fm.removeItem(at: old) }
        }
    }
}

extension JSONEncoder {
    static var cgt: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

extension JSONDecoder {
    static var cgt: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
