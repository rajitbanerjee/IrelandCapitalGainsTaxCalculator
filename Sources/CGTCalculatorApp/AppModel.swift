import SwiftUI
import AppKit
import CGTEngine

struct Banner: Identifiable {
    enum Kind { case success, warning, error }
    let id = UUID()
    var kind: Kind
    var message: String
    var canUndo = false
    var showChecks = false
}

@MainActor
@Observable
final class AppModel {
    var data = AppData()
    var report = Report.empty
    var status = ""
    var busy = false
    var showImporter = false
    var banner: Banner?
    /// Prefill for the Add Transaction sheet (set by "fix" buttons in Checks).
    var addPrefill: (isin: String, ticker: String)?
    var showAdd = false
    var showRestore = false
    var pane: Pane = Pane(rawValue: UserDefaults.standard.string(forKey: "pane") ?? "") ?? .home {
        didSet { UserDefaults.standard.set(pane.rawValue, forKey: "pane") }
    }
    /// Set when the data file exists but couldn't be read; saving is disabled to avoid overwriting it.
    var loadError: String?
    /// Non-nil while the data file is being read (shown as a blocking overlay; saving is paused).
    var loadingMessage: String?
    var dataDirectory: URL = DataStore.directory

    /// The main window's undo manager (Edit → Undo ⌘Z / Redo ⇧⌘Z). Set by ContentView.
    weak var undoManager: UndoManager? {
        didSet { undoManager?.levelsOfUndo = 100 }
    }
    private var lastCoalesce: (key: String, at: Date)?
    /// Disk writes (saves and backups) run in order on this queue, so a slow cloud drive never freezes the UI.
    private let io = DispatchQueue(label: "IrelandCGT.store", qos: .userInitiated)
    private var pendingWrites = 0
    /// True when a write has taken more than a moment (shown in the status bar).
    var savingSlowly = false
    private var lastSeenModification: Date?

    var canUndo: Bool { undoManager?.canUndo ?? false }

    init() {
        Task {
            await load(message: "Loading your data…")
            await fetchFX()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [io] _ in
            // Give queued writes a few seconds to finish before quitting.
            let done = DispatchSemaphore(value: 0)
            io.async { done.signal() }
            _ = done.wait(timeout: .now() + 5)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadIfChangedOnDisk() }
        }
    }

    // MARK: Persistence

    /// Reads the current data folder off the main thread, with a loading overlay.
    /// Never blocks the UI, even when a cloud drive has to download the file first.
    private func load(message: String) async {
        loadingMessage = message
        defer { loadingMessage = nil }
        await withCheckedContinuation { c in io.async { c.resume() } } // let queued writes land first
        let dir = DataStore.directory
        do {
            apply(try await Self.read(dir), from: dir)
        } catch {
            data = AppData()
            dataDirectory = dir
            loadError = "Could not read \(DataStore.dataFile(in: dir).path): \(Self.describe(error)) Saving is paused so nothing is overwritten. Fix it, then choose Data → Reload Data."
            recompute()
        }
    }

    private func apply(_ loaded: AppData?, from dir: URL) {
        data = loaded ?? AppData()
        dataDirectory = dir
        loadError = nil
        lastSeenModification = DataStore.modificationDate
        recompute()
    }

    func reloadFromDisk() async {
        guard loadingMessage == nil else { return }
        await load(message: "Reloading your data…")
        clearUndo()
        if loadError == nil { show(.success, "Reloaded \(data.transactions.count) transactions from \(dataDirectory.lastPathComponent).") }
        await fetchFX()
    }

    struct ReadTimeout: LocalizedError {
        var errorDescription: String? {
            "It took too long to read. If the folder is in a cloud drive, wait for it to finish syncing (or make the folder available offline) and try again."
        }
    }

    private static func describe(_ error: Error) -> String {
        if error is ReadTimeout || error is CocoaError || (error as NSError).domain == NSCocoaErrorDomain {
            return error.localizedDescription
        }
        return "The file isn't valid calculator data (\(error.localizedDescription))."
    }

    /// Reads `dir`'s data file on a background queue. Gives up waiting after `timeout`
    /// (the read itself can't be cancelled, but the app stays responsive).
    nonisolated private static func read(_ dir: URL, timeout: TimeInterval = 90) async throws -> AppData? {
        try await read(file: DataStore.dataFile(in: dir), timeout: timeout)
    }

    nonisolated private static func read(file: URL, timeout: TimeInterval = 90) async throws -> AppData? {
        final class Once: @unchecked Sendable {
            private let lock = NSLock()
            private var cont: CheckedContinuation<AppData?, Error>?
            init(_ c: CheckedContinuation<AppData?, Error>) { cont = c }
            func resume(_ r: Result<AppData?, Error>) {
                lock.lock(); let c = cont; cont = nil; lock.unlock()
                c?.resume(with: r)
            }
        }
        return try await withCheckedThrowingContinuation { c in
            let once = Once(c)
            DispatchQueue.global(qos: .userInitiated).async { once.resume(Result { try DataStore.read(file: file) }) }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { once.resume(.failure(ReadTimeout())) }
        }
    }

    func recompute() { report = data.report() }

    func save() { persist(backup: false) }

    private func persist(backup: Bool) {
        let canSave = loadError == nil && loadingMessage == nil
        guard canSave || backup else { return }
        write(backup: backup, save: canSave ? data : nil)
    }

    /// Queues a backup and/or a save of `snapshot` for the current data folder.
    private func write(backup: Bool, save snapshot: AppData?) {
        let dir = DataStore.directory
        pendingWrites += 1
        io.async { [weak self] in
            if backup { DataStore.backup(in: dir) }
            var failure: String?
            if let snapshot {
                do { try DataStore.save(snapshot, in: dir) } catch { failure = error.localizedDescription }
            }
            let modified = DataStore.modificationDate(in: dir)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.writeFinished(dir: dir, saved: snapshot != nil, modified: modified, failure: failure)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.pendingWrites > 0 { self.savingSlowly = true }
            }
        }
    }

    private func writeFinished(dir: URL, saved: Bool, modified: Date?, failure: String?) {
        pendingWrites -= 1
        if pendingWrites == 0 { savingSlowly = false }
        if let failure {
            show(.error, "Couldn't save to \(DataStore.dataFile(in: dir).path): \(failure)")
        } else if saved, dir.standardizedFileURL == dataDirectory.standardizedFileURL {
            lastSeenModification = modified
        }
    }

    /// Picks up changes written by a sync client (e.g. Google Drive) or another Mac.
    func reloadIfChangedOnDisk() {
        guard loadingMessage == nil, pendingWrites == 0, let m = DataStore.modificationDate, let seen = lastSeenModification,
              m > seen.addingTimeInterval(0.5) else { return }
        Task {
            await load(message: "Loading changes synced from another Mac…")
            clearUndo()
            if loadError == nil {
                show(.success, "Reloaded data that changed in \(dataDirectory.lastPathComponent) (e.g. synced from another Mac).")
            }
        }
    }

    /// Records the current data so the change about to be made can be undone (and redone).
    /// Edits with the same `coalesceKey` within 2 seconds (e.g. typing in a field) undo as one step.
    private func checkpoint(_ label: String, coalesceKey: String? = nil) {
        let now = Date()
        if let key = coalesceKey, let last = lastCoalesce, last.key == key, now.timeIntervalSince(last.at) < 2 {
            lastCoalesce = (key, now)
            return
        }
        lastCoalesce = coalesceKey.map { ($0, now) }
        registerUndo(label, restoring: data)
    }

    private func registerUndo(_ label: String, restoring snapshot: AppData) {
        guard let um = undoManager else { return }
        um.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                let undoing = model.undoManager?.isUndoing ?? true
                let current = model.data
                var restored = snapshot
                restored.fx = current.fx // exchange rates are a cache, not an edit: keep what's been fetched
                model.data = restored
                model.lastCoalesce = nil
                model.commit()
                model.registerUndo(label, restoring: current) // the opposite action (redo, or undo again)
                model.show(.success, "\(undoing ? "Undid" : "Redid") “\(label)”.")
            }
        }
        um.setActionName(label)
    }

    private func clearUndo() {
        undoManager?.removeAllActions()
        lastCoalesce = nil
    }

    private func commit(backup: Bool = false) {
        recompute()
        persist(backup: backup)
    }

    func undo() { undoManager?.undo() }

    func show(_ kind: Banner.Kind, _ message: String, canUndo: Bool = false, showChecks: Bool = false) {
        banner = Banner(kind: kind, message: message, canUndo: canUndo, showChecks: showChecks)
        // Read the message out for VoiceOver users.
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    var errorCount: Int { report.checks.filter { $0.severity == .error }.count }

    // MARK: Import

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty, loadingMessage == nil else { return }
        Task { await importFiles(reading: urls) }
    }

    private func importFiles(reading urls: [URL]) async {
        loadingMessage = "Importing…"
        // Read the files in the background: a CSV in a cloud drive may have to download first.
        let texts: [(url: URL, text: Result<String, Error>)] = await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                c.resume(returning: urls.map { url in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return (url, Result { try String(contentsOf: url, encoding: .utf8) })
                })
            }
        }
        loadingMessage = nil
        checkpoint("Import")
        write(backup: true, save: nil)
        var added = 0, dups = 0, ignored = 0
        var problems: [String] = []
        for (url, text) in texts {
            do {
                let res = try T212Importer.parse(text: try text.get(), source: url.lastPathComponent, startSeq: data.nextSeq)
                let m = data.merge(res)
                added += m.added; dups += m.duplicates; ignored += res.ignoredRows
                problems += res.warnings
            } catch {
                problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        commit()
        var msg = added == 0 ? "No new trades found" : "Imported \(added) new trade\(added == 1 ? "" : "s")"
        if dups > 0 { msg += ", \(dups) already in the app" }
        if ignored > 0 { msg += ", \(ignored) non-trade rows skipped" }
        msg += "."
        if !problems.isEmpty { msg += " " + problems.prefix(2).joined(separator: " ") }
        let kind: Banner.Kind = problems.isEmpty ? (errorCount > 0 ? .warning : .success) : .warning
        if errorCount > 0 { msg += " \(errorCount) problem\(errorCount == 1 ? "" : "s") need attention." }
        show(kind, msg, canUndo: added > 0, showChecks: errorCount > 0)
        Task { await fetchFX() }
    }

    // MARK: FX

    func fetchFX() async {
        guard !busy, loadingMessage == nil, loadError == nil, !ECB.missing(for: data.transactions, cache: data.fx).isEmpty else { return }
        busy = true
        status = "Fetching ECB exchange rates…"
        var fx = data.fx
        let errs = await ECB.fill(&fx, for: data.transactions)
        data.fx = fx
        commit()
        busy = false
        status = ""
        if !errs.isEmpty {
            show(.error, "Couldn't fetch exchange rates. Check your internet connection, or set rates manually in Transactions. (\(errs.first ?? ""))")
        }
    }

    func setFX(_ ids: Set<String>, rate: Double?) {
        checkpoint(rate == nil ? "Use ECB Rate" : "Set FX Rate")
        for i in data.transactions.indices where ids.contains(data.transactions[i].id) {
            data.transactions[i].fxToEUR = (data.transactions[i].totalCurrency == "EUR") ? nil : rate
        }
        commit()
        // "Use ECB Rate" needs the ECB rate for those dates, which may never have been fetched
        // (e.g. every trade in that currency previously had its own rate).
        if rate == nil { Task { await fetchFX() } }
    }

    // MARK: Edits

    func setTreatment(isins: Set<String>, _ t: TaxTreatment) {
        checkpoint(t == .excluded ? "Exclude from CGT" : "Include in CGT")
        for isin in isins { data.treatments[isin] = t }
        commit()
        show(.success, t == .excluded ? "Excluded \(isins.count) share\(isins.count == 1 ? "" : "s") from CGT." : "Included in CGT.", canUndo: true)
    }

    func delete(_ ids: Set<String>) {
        checkpoint(ids.count == 1 ? "Delete Transaction" : "Delete Transactions")
        data.transactions.removeAll { ids.contains($0.id) }
        commit(backup: true)
        show(.success, "Deleted \(ids.count) transaction\(ids.count == 1 ? "" : "s").", canUndo: true)
    }

    func add(_ t: Tx) {
        checkpoint("Add Transaction")
        var t = t
        t.seq = data.nextSeq; data.nextSeq += 1
        data.transactions.append(t)
        commit(backup: true)
        show(.success, "Added \(t.ticker.isEmpty ? t.isin : t.ticker) \(t.kind == .buy ? "buy" : "sale").", canUndo: true)
        Task { await fetchFX() }
    }

    func payment(_ year: Int) -> Payment { data.payments[String(year)] ?? Payment() }
    func setPayment(_ year: Int, _ p: Payment) {
        guard p != payment(year) else { return }
        checkpoint("Edit \(year) Payment", coalesceKey: "payment-\(year)")
        data.payments[String(year)] = p
        save()
    }

    func updateSettings(_ s: TaxSettings) {
        checkpoint("Change Tax Rules", coalesceKey: "settings")
        data.settings = s
        commit()
    }

    func resetAll() {
        checkpoint("Clear All Data")
        write(backup: true, save: nil)
        data = AppData()
        commit()
        show(.success, "All data cleared. A backup was saved in the Backups folder.", canUndo: true)
    }

    // MARK: Data folder

    func chooseDataFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use This Folder"
        panel.message = "Choose where the app keeps its data. Pick a folder your cloud drive syncs (e.g. Documents/CGT) so you can restore it on another Mac."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await switchDataFolder(to: url) }
    }

    func useDefaultDataFolder() { Task { await switchDataFolder(to: nil) } }

    /// Switches to `url` (nil = default). If the folder already has data, asks whether to open it or replace it.
    private func switchDataFolder(to url: URL?) async {
        guard loadingMessage == nil else { return }
        let target = url ?? DataStore.defaultDirectory
        guard target.standardizedFileURL != dataDirectory.standardizedFileURL else { return }
        loadingMessage = "Reading data in \(target.lastPathComponent)…"
        let existing: AppData?
        do {
            existing = try await Self.read(target)
        } catch {
            loadingMessage = nil
            show(.error, "Couldn't read the data in \(target.path): \(Self.describe(error)) Nothing was changed.")
            return
        }
        loadingMessage = nil
        var replace = true
        if let existing {
            let alert = NSAlert()
            alert.messageText = "This folder already has calculator data"
            alert.informativeText = "It contains \(existing.transactions.count) transactions. Open that data, or replace it with the data you have now (\(data.transactions.count) transactions)? A backup is kept either way."
            alert.addButton(withTitle: "Open Existing Data")
            alert.addButton(withTitle: "Replace With Current Data")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn: replace = false
            case .alertSecondButtonReturn: replace = true
            default: return
            }
        }
        do {
            try DataStore.setCustomDirectory(url)
        } catch {
            show(.error, "Couldn't change the data folder: \(error.localizedDescription)"); return
        }
        clearUndo()
        if replace {
            let current = data
            dataDirectory = DataStore.directory
            write(backup: true, save: nil)
            data = current
            loadError = nil
            save(); recompute()
            show(.success, "Your data is now saved in \(DataStore.directory.path).")
        } else {
            apply(existing, from: DataStore.directory)
            show(.success, "Opened \(data.transactions.count) transactions from \(DataStore.directory.path).")
            await fetchFX()
        }
    }

    // MARK: Backups

    struct BackupInfo: Identifiable, Hashable, Sendable {
        let url: URL
        let date: Date
        var transactions: Int?
        var problem: String?
        var id: URL { url }
    }

    /// Backups in the data folder, newest first, with their transaction counts (read in the background).
    func loadBackups() async -> [BackupInfo] {
        let list = DataStore.listBackups()
        var out: [BackupInfo] = []
        for b in list {
            var info = BackupInfo(url: b.url, date: b.date)
            do { info.transactions = try await Self.read(file: b.url, timeout: 30)?.transactions.count }
            catch { info.problem = Self.describe(error) }
            out.append(info)
        }
        return out
    }

    /// Replaces the current data with a backup. The current data is backed up first, and ⌘Z undoes it.
    func restore(_ backup: BackupInfo) async {
        guard loadingMessage == nil else { return }
        loadingMessage = "Restoring backup…"
        let restored: AppData?
        do { restored = try await Self.read(file: backup.url) }
        catch {
            loadingMessage = nil
            show(.error, "Couldn't read that backup: \(Self.describe(error)) Nothing was changed.")
            return
        }
        loadingMessage = nil
        guard var restored else { show(.error, "That backup no longer exists. Nothing was changed."); return }
        checkpoint("Restore Backup")
        write(backup: true, save: nil)
        for (ccy, table) in data.fx.rates { restored.fx.merge(ccy, table) } // keep fetched exchange rates
        data = restored
        loadError = nil
        commit()
        show(.success, "Restored the backup from \(Fmt.backupDate(backup.date)) (\(data.transactions.count) transactions). Your previous data was backed up first.", canUndo: true)
        await fetchFX()
    }

    func revealDataFolder() {
        try? FileManager.default.createDirectory(at: DataStore.directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(DataStore.directory)
    }

    // MARK: Export

    func export() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose a folder for the CSV exports"
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        do {
            let urls = try Exporter.writeAll(report, payments: data.payments, to: dir)
            show(.success, "Exported \(urls.count) CSV files to \(dir.lastPathComponent).")
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        } catch {
            show(.error, "Export failed: \(error.localizedDescription)")
        }
    }

    func eur(_ t: Tx) -> Double? { CGTCalculator.eurAmount(t, fx: data.fx) }
}

// MARK: - Formatting

enum Fmt {
    static let euro: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency; f.currencyCode = "EUR"; f.locale = Locale(identifier: "en_IE")
        return f
    }()
    static func eur(_ x: Double?) -> String {
        guard let x else { return "-" }
        return euro.string(from: NSNumber(value: abs(x) < 0.005 ? 0 : x)) ?? "-"
    }
    static let euroWhole: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency; f.currencyCode = "EUR"; f.locale = Locale(identifier: "en_IE")
        f.maximumFractionDigits = 0; f.minimumFractionDigits = 0
        return f
    }()
    /// Whole-euro amount (CGT due is always a whole number).
    static func whole(_ x: Double) -> String { euroWhole.string(from: NSNumber(value: x)) ?? "-" }
    static func num(_ x: Double, _ maxDigits: Int = 6) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal; f.maximumFractionDigits = maxDigits; f.locale = Locale(identifier: "en_IE")
        return f.string(from: NSNumber(value: x)) ?? "\(x)"
    }
    static func pct(_ x: Double) -> String { String(format: "%g%%", x * 100) }
    static func date(_ d: Date) -> String { IrishDates.format(d) }
    /// Backup times, in this Mac's local time: "2026-12-29 14:30:05".
    static func backupDate(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: d)
    }
}

extension Color {
    static func gain(_ x: Double?) -> Color {
        guard let x else { return .secondary }
        return x > 0.005 ? .positive : (x < -0.005 ? .negative : .primary)
    }
}

typealias Tx = CGTEngine.Transaction

// MARK: - Typography (user-adjustable text size)

enum TextSize: String, CaseIterable, Identifiable {
    case small, standard, large, larger, largest, huge
    static let defaultSize: TextSize = .large
    var id: String { rawValue }
    var scale: CGFloat {
        switch self {
        case .small: return 0.9; case .standard: return 1.0; case .large: return 1.15
        case .larger: return 1.3; case .largest: return 1.5; case .huge: return 1.75
        }
    }
    var label: String {
        switch self {
        case .small: return "Small"; case .standard: return "Standard"; case .large: return "Large"
        case .larger: return "Larger"; case .largest: return "Largest"; case .huge: return "Huge"
        }
    }
}

/// View → Zoom In / Zoom Out / Actual Size (⌘+ / ⌘− / ⌘0). Steps through TextSize, stored under "textSize".
@MainActor
enum Zoom {
    static let key = "textSize"
    static var current: TextSize {
        TextSize(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .defaultSize
    }
    static func step(_ delta: Int) {
        let all = TextSize.allCases
        let i = all.firstIndex(of: current) ?? 0
        let next = all[max(0, min(all.count - 1, i + delta))]
        UserDefaults.standard.set(next.rawValue, forKey: key)
    }
    static func reset() { UserDefaults.standard.set(TextSize.defaultSize.rawValue, forKey: key) }

    /// Also accept ⌘= (the unshifted + key), as Safari and other Mac apps do.
    static func installEqualsShortcut() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods == .command, event.charactersIgnoringModifiers == "=" {
                MainActor.assumeIsolated { step(+1) }
                return nil
            }
            return event
        }
    }
}

enum AppTextStyle {
    case largeTitle, title, title2, title3, headline, body, callout, subheadline, caption, stat, statSmall, mono

    func font(_ s: CGFloat) -> Font {
        switch self {
        case .largeTitle: return .system(size: 28 * s, weight: .bold)
        case .title: return .system(size: 22 * s, weight: .semibold)
        case .title2: return .system(size: 18 * s, weight: .semibold)
        case .title3: return .system(size: 15 * s, weight: .semibold)
        case .headline: return .system(size: 13 * s, weight: .semibold)
        case .body: return .system(size: 13 * s)
        case .callout: return .system(size: 12 * s)
        case .subheadline: return .system(size: 11.5 * s)
        case .caption: return .system(size: 11 * s)
        case .stat: return .system(size: 28 * s, weight: .semibold, design: .rounded)
        case .statSmall: return .system(size: 19 * s, weight: .semibold, design: .rounded)
        case .mono: return .system(size: 12.5 * s, design: .monospaced)
        }
    }
}

struct AppFontModifier: ViewModifier {
    @AppStorage("textSize") private var size: TextSize = .large
    let style: AppTextStyle
    func body(content: Content) -> some View { content.font(style.font(size.scale)) }
}

extension View {
    func appFont(_ style: AppTextStyle) -> some View { modifier(AppFontModifier(style: style)) }
}
