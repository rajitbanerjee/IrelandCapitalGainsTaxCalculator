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
    var pane: Pane = Pane(rawValue: UserDefaults.standard.string(forKey: "pane") ?? "") ?? .home {
        didSet { UserDefaults.standard.set(pane.rawValue, forKey: "pane") }
    }
    /// Set when the data file exists but couldn't be read; saving is disabled to avoid overwriting it.
    var loadError: String?
    var dataDirectory: URL = DataStore.directory

    private var undoStack: [(label: String, data: AppData)] = []
    private var lastSeenModification: Date?

    var undoLabel: String? { undoStack.last?.label }

    init() {
        load()
        Task { await fetchFX() }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadIfChangedOnDisk() }
        }
    }

    // MARK: Persistence

    private func load() {
        dataDirectory = DataStore.directory
        loadError = nil
        do { data = try DataStore.load() }
        catch {
            data = AppData()
            loadError = "Could not read \(DataStore.file.path): \(error.localizedDescription). Saving is disabled until this is fixed."
        }
        lastSeenModification = DataStore.modificationDate
        recompute()
    }

    func recompute() { report = data.report() }

    func save() {
        guard loadError == nil else { return }
        do {
            try DataStore.save(data)
            lastSeenModification = DataStore.modificationDate
        } catch {
            show(.error, "Couldn't save to \(DataStore.file.path): \(error.localizedDescription)")
        }
    }

    /// Picks up changes written by a sync client (e.g. Google Drive) or another Mac.
    func reloadIfChangedOnDisk() {
        guard let m = DataStore.modificationDate, let seen = lastSeenModification, m > seen.addingTimeInterval(0.5) else { return }
        load()
        undoStack.removeAll()
        show(.success, "Reloaded data that changed in \(dataDirectory.lastPathComponent) (e.g. synced from another Mac).")
    }

    private func checkpoint(_ label: String) {
        undoStack.append((label, data))
        if undoStack.count > 20 { undoStack.removeFirst() }
    }

    private func commit(backup: Bool = false) {
        if backup { DataStore.backup() }
        save(); recompute()
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        data = last.data
        commit()
        show(.success, "Undid: \(last.label).")
    }

    func show(_ kind: Banner.Kind, _ message: String, canUndo: Bool = false, showChecks: Bool = false) {
        banner = Banner(kind: kind, message: message, canUndo: canUndo, showChecks: showChecks)
        // Read the message out for VoiceOver users.
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    var errorCount: Int { report.checks.filter { $0.severity == .error }.count }

    // MARK: Import

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        checkpoint("import")
        DataStore.backup()
        var added = 0, dups = 0, ignored = 0
        var problems: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                let res = try T212Importer.parse(text: text, source: url.lastPathComponent, startSeq: data.nextSeq)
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
        guard !busy, !ECB.missing(for: data.transactions, cache: data.fx).isEmpty else { return }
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
        checkpoint("FX rate change")
        for i in data.transactions.indices where ids.contains(data.transactions[i].id) {
            data.transactions[i].fxToEUR = (data.transactions[i].totalCurrency == "EUR") ? nil : rate
        }
        commit()
    }

    // MARK: Edits

    func setTreatment(isins: Set<String>, _ t: TaxTreatment) {
        checkpoint(t == .excluded ? "exclude from CGT" : "include in CGT")
        for isin in isins { data.treatments[isin] = t }
        commit()
        show(.success, t == .excluded ? "Excluded \(isins.count) share\(isins.count == 1 ? "" : "s") from CGT." : "Included in CGT.", canUndo: true)
    }

    func delete(_ ids: Set<String>) {
        checkpoint("delete")
        data.transactions.removeAll { ids.contains($0.id) }
        commit(backup: true)
        show(.success, "Deleted \(ids.count) transaction\(ids.count == 1 ? "" : "s").", canUndo: true)
    }

    func add(_ t: Tx) {
        checkpoint("add transaction")
        var t = t
        t.seq = data.nextSeq; data.nextSeq += 1
        data.transactions.append(t)
        commit(backup: true)
        show(.success, "Added \(t.ticker.isEmpty ? t.isin : t.ticker) \(t.kind == .buy ? "buy" : "sale").", canUndo: true)
        Task { await fetchFX() }
    }

    func payment(_ year: Int) -> Payment { data.payments[String(year)] ?? Payment() }
    func setPayment(_ year: Int, _ p: Payment) { data.payments[String(year)] = p; save() }

    func updateSettings(_ s: TaxSettings) { data.settings = s; commit() }

    func resetAll() {
        checkpoint("clear all data")
        DataStore.backup()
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
        switchDataFolder(to: url)
    }

    func useDefaultDataFolder() { switchDataFolder(to: nil) }

    /// Switches to `url` (nil = default). If the folder already has data, asks whether to open it or replace it.
    private func switchDataFolder(to url: URL?) {
        let target = url ?? DataStore.defaultDirectory
        guard target.standardizedFileURL != dataDirectory.standardizedFileURL else { return }
        var replace = true
        if let existing = DataStore.peek(target) {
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
        undoStack.removeAll()
        if replace {
            let current = data
            dataDirectory = DataStore.directory
            DataStore.backup()
            data = current
            loadError = nil
            save(); recompute()
            show(.success, "Your data is now saved in \(DataStore.directory.path).")
        } else {
            load()
            show(.success, "Opened \(data.transactions.count) transactions from \(DataStore.directory.path).")
        }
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
    case standard, large, larger
    var id: String { rawValue }
    var scale: CGFloat {
        switch self { case .standard: return 1.0; case .large: return 1.15; case .larger: return 1.3 }
    }
    var label: String {
        switch self { case .standard: return "Standard"; case .large: return "Large"; case .larger: return "Larger" }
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
