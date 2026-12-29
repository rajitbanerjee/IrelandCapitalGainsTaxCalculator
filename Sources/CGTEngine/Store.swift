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
    public static var modificationDate: Date? { modificationDate(in: directory) }

    public static func modificationDate(in dir: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: dataFile(in: dir).path))?[.modificationDate] as? Date
    }

    /// Reads the data file in `dir` without making it current. Returns nil if there is no data file;
    /// throws if it exists but can't be read or decoded. Blocks while a cloud drive downloads the file,
    /// so call it off the main thread.
    public static func peek(_ dir: URL) throws -> AppData? {
        try read(file: dataFile(in: dir))
    }

    /// Reads any data file (e.g. a backup). Returns nil if it doesn't exist; throws if it can't be decoded.
    public static func read(file: URL) throws -> AppData? {
        guard let d = try coordinatedRead(file) else { return nil }
        return try JSONDecoder.cgt.decode(AppData.self, from: d)
    }

    /// Reads a file through NSFileCoordinator, so cloud-drive placeholders (Google Drive, iCloud Drive,
    /// Dropbox) are downloaded before reading. Returns nil if the file doesn't exist.
    static func coordinatedRead(_ url: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { u in
            result = Result { try Data(contentsOf: u) }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    public static var file: URL { dataFile(in: directory) }
    public static var backups: URL { directory.appendingPathComponent("Backups", isDirectory: true) }

    static let backupNameFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    /// Backups in the current data folder, newest first, with the time each was made.
    public static func listBackups() -> [(url: URL, date: Date)] {
        let items = (try? FileManager.default.contentsOfDirectory(at: backups, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return items
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix("data-") }
            .map { url -> (url: URL, date: Date) in
                let stamp = url.deletingPathExtension().lastPathComponent.dropFirst("data-".count)
                let date = backupNameFormat.date(from: String(stamp.prefix(15)))
                    ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return (url, date)
            }
            .sorted { $0.date > $1.date }
    }

    public static func load() throws -> AppData {
        try peek(directory) ?? AppData()
    }

    public static func save(_ app: AppData) throws { try save(app, in: directory) }

    /// Writes `app` to the data file in `dir`. Can block while a cloud drive syncs: call it off the main thread.
    public static func save(_ app: AppData, in dir: URL) throws {
        let file = dataFile(in: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder.cgt.encode(app)
        var writeError: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &coordinationError) { u in
            do { try data.write(to: u, options: .atomic) } catch { writeError = error }
        }
        if let e = coordinationError ?? writeError { throw e }
    }

    /// Copies the current data file into Backups/ (keeps the newest 30).
    public static func backup() { backup(in: directory) }

    /// Copies the data file in `dir` into its Backups folder (keeps the newest 30). Call it off the main thread.
    public static func backup(in dir: URL) {
        let fm = FileManager.default
        let file = dataFile(in: dir)
        let backups = dir.appendingPathComponent("Backups", isDirectory: true)
        guard fm.fileExists(atPath: file.path) else { return }
        try? fm.createDirectory(at: backups, withIntermediateDirectories: true)
        var dest = backups.appendingPathComponent("data-\(backupNameFormat.string(from: Date())).json")
        if fm.fileExists(atPath: dest.path) { // two backups in the same second
            dest = backups.appendingPathComponent("data-\(backupNameFormat.string(from: Date()))-\(UUID().uuidString.prefix(4)).json")
        }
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
