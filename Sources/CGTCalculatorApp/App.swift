import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CGTEngine

@main
struct IrelandCGTCalculatorApp: App {
    @State private var model = AppModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        Zoom.installEqualsShortcut()
    }

    var body: some Scene {
        WindowGroup(AppInfo.name) {
            ContentView()
                .environment(model)
                .appFont(.body)
                .frame(minWidth: 1100, minHeight: 700)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Trading 212 CSV…") { model.showImporter = true }
                    .keyboardShortcut("o")
                    .disabled(model.loadingMessage != nil)
                Button("Export CSVs…") { model.export() }
                    .keyboardShortcut("e")
                    .disabled(model.data.transactions.isEmpty)
            }
            CommandGroup(before: .sidebar) {
                ForEach(Array(Pane.allCases.enumerated()), id: \.element) { i, p in
                    Button(p.rawValue) { model.pane = p }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
                Divider()
            }
            CommandGroup(after: .sidebar) {
                Divider()
                Button("Zoom In") { Zoom.step(+1) }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom Out") { Zoom.step(-1) }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Actual Size") { Zoom.reset() }
                    .keyboardShortcut("0", modifiers: .command)
            }
            CommandMenu("Data") {
                Button("Fetch Missing Exchange Rates") { Task { await model.fetchFX() } }
                    .disabled(model.busy)
                Divider()
                Button("Choose Data Folder…") { model.chooseDataFolder() }
                Button("Show Data Folder in Finder") { model.revealDataFolder() }
                Button("Restore from Backup…") { model.showRestore = true }
                    .disabled(model.loadingMessage != nil)
                Button("Reload Data") { Task { await model.reloadFromDisk() } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(model.loadingMessage != nil)
            }
            CommandGroup(replacing: .help) {
                Button("\(AppInfo.name) Guide") { model.pane = .home }
                    .keyboardShortcut("?", modifiers: .command)
            }
        }
        Settings {
            SettingsView().environment(model).appFont(.body).frame(width: 640)
        }
    }
}

/// Covers the window while data is being read, so nothing can be edited (and saved over) mid-load.
/// The spinner appears after a short delay so fast local loads don't flash.
struct LoadingOverlay: View {
    let message: String
    @State private var visible = false

    var body: some View {
        ZStack {
            Rectangle().fill(.background.opacity(visible ? 0.6 : 0.01))
            if visible {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                    Text(message).appFont(.title3)
                    Text("If your data folder is in a cloud drive, this can take a moment while the file downloads.")
                        .appFont(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(28)
                .frame(maxWidth: 420)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {}
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.easeOut(duration: 0.15)) { visible = true }
        }
    }
}

enum AppInfo {
    static let name = "Ireland Capital Gains Tax Calculator"
}

enum Pane: String, CaseIterable, Identifiable {
    case home = "Home", dashboard = "Dashboard", disposals = "Disposals", holdings = "Holdings",
         transactions = "Transactions", checks = "Checks"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house"
        case .dashboard: return "eurosign.circle"
        case .disposals: return "arrow.up.right.square"
        case .holdings: return "tray.full"
        case .transactions: return "list.bullet.rectangle"
        case .checks: return "checkmark.shield"
        }
    }
    static let groups: [(String, [Pane])] = [
        ("Overview", [.home, .dashboard]),
        ("Records", [.disposals, .holdings, .transactions]),
        ("Review", [.checks]),
    ]
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @State private var dropTargeted = false

    var body: some View {
        @Bindable var model = model
        let pane = Binding<Pane?>(get: { model.pane }, set: { if let p = $0 { model.pane = p } })
        NavigationSplitView {
            List(selection: pane) {
                ForEach(Pane.groups, id: \.0) { title, panes in
                    Section(title) {
                        ForEach(panes) { p in
                            Label {
                                HStack {
                                    Text(p.rawValue)
                                    if p == .checks { Spacer(); ChecksBadge() }
                                }
                            } icon: { Image(systemName: p.icon) }
                            .tag(p)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            VStack(spacing: 0) {
                if let err = model.loadError {
                    Label(err, systemImage: "xmark.octagon.fill")
                        .foregroundStyle(.white).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.negative)
                }
                if let b = model.banner { BannerView(banner: b) }
                Group {
                    if model.pane == .home {
                        HomeView(pane: pane)
                    } else if model.data.transactions.isEmpty {
                        EmptyStateView()
                    } else {
                        switch model.pane {
                        case .home: HomeView(pane: pane)
                        case .dashboard: DashboardView()
                        case .disposals: DisposalsView()
                        case .holdings: HoldingsView()
                        case .transactions: TransactionsView()
                        case .checks: ChecksView()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                StatusBar()
            }
            .navigationTitle(model.pane.rawValue)
            .navigationSubtitle(AppInfo.name)
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .padding(6)
                        .overlay(Label("Drop Trading 212 CSV files to import", systemImage: "square.and.arrow.down")
                                    .appFont(.title2).padding()
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10)))
                }
            }
        }
        .overlay {
            if let message = model.loadingMessage { LoadingOverlay(message: message) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let csvs = urls.filter { ["csv", "txt"].contains($0.pathExtension.lowercased()) }
            if csvs.isEmpty { model.show(.error, "Only CSV files can be imported. In Trading 212, use History → Export.") }
            else { model.importFiles(csvs) }
            return true
        } isTargeted: { dropTargeted = $0 }
        .fileImporter(isPresented: $model.showImporter,
                      allowedContentTypes: [.commaSeparatedText, .plainText],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { model.importFiles(urls) }
        }
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { _, um in model.undoManager = um }
        .sheet(isPresented: $model.showRestore) { RestoreBackupSheet() }
        .sheet(isPresented: $model.showAdd) { AddTransactionSheet(prefill: model.addPrefill) }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.showImporter = true } label: { Label("Import", systemImage: "square.and.arrow.down") }
                    .help("Import Trading 212 CSV exports (⌘O). Duplicates are skipped.")
                Button { model.export() } label: { Label("Export", systemImage: "square.and.arrow.up") }
                    .help("Export Annual CGT, Disposals, Matching Detail and Holdings as CSV (⌘E)")
                    .disabled(model.data.transactions.isEmpty)
            }
        }
    }
}

struct BannerView: View {
    @Environment(AppModel.self) private var model
    let banner: Banner
    var body: some View {
        let (icon, tint): (String, Color) = {
            switch banner.kind {
            case .success: return ("checkmark.circle.fill", .positive)
            case .warning: return ("exclamationmark.triangle.fill", .caution)
            case .error: return ("xmark.octagon.fill", .negative)
            }
        }()
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint).appFont(.title3)
            Text(banner.message).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Spacer()
            if banner.showChecks { Button("Review Checks") { model.pane = .checks; model.banner = nil } }
            if banner.canUndo && model.canUndo { Button("Undo") { model.undo() } }
            Button { model.banner = nil } label: {
                Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.borderless).help("Dismiss")
            .accessibilityLabel("Dismiss message")
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(tint.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
    }
}

struct ChecksBadge: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let errors = model.report.checks.filter { $0.severity == .error }.count
        let warnings = model.report.checks.filter { $0.severity == .warning }.count
        if errors > 0 {
            Text("\(errors)").font(.caption.bold()).padding(.horizontal, 6).background(Color.negative, in: Capsule()).foregroundStyle(.white)
                .accessibilityLabel("\(errors) errors")
        } else if warnings > 0 {
            Text("\(warnings)").font(.caption.bold()).padding(.horizontal, 6).background(Color.caution, in: Capsule()).foregroundStyle(.white)
                .accessibilityLabel("\(warnings) warnings")
        } else {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.positive)
                .accessibilityLabel("No problems")
        }
    }
}

struct StatusBar: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 8) {
            if model.busy || model.savingSlowly { ProgressView().controlSize(.small).tint(Color.info) }
            Text(model.savingSlowly && model.status.isEmpty ? "Saving… (waiting for \(model.dataDirectory.lastPathComponent) to sync)"
                 : model.status.isEmpty ? "\(model.data.transactions.count) transactions" : model.status)
                .lineLimit(1).appFont(.callout)
                .foregroundStyle(model.busy || model.savingSlowly ? Color.info : .secondary)
                .fontWeight(model.busy || model.savingSlowly ? .medium : .regular)
            Spacer()
            Button { model.revealDataFolder() } label: {
                Label(model.dataDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), systemImage: "folder")
                    .appFont(.callout).lineLimit(1).truncationMode(.middle)
            }
            .buttonStyle(.borderless).foregroundStyle(.secondary)
            .help("Data folder. Click to show in Finder; change it in Settings (⌘,).")
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.bar)
    }
}

struct EmptyStateView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.badge.plus").font(.system(size: 56)).foregroundStyle(.secondary)
            Text("Import your transactions").appFont(.title)
            Text("Drop Trading 212 CSV exports anywhere in this window, or click Import.\nFirst time? Import your full trading history first.\nSee Home for step-by-step instructions.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Import CSV…") { model.showImporter = true }.controlSize(.large)
        }
        .padding(40)
    }
}

struct RestoreBackupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var backups: [AppModel.BackupInfo]?
    @State private var selection: AppModel.BackupInfo.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Restore from Backup").appFont(.title2)
            Text("A backup is saved just before every import, add, delete and clear. Pick the one from just before the change you want to reverse.")
                .appFont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Group {
                if let backups, backups.isEmpty {
                    ContentUnavailableView("No backups yet", systemImage: "clock.arrow.circlepath",
                                           description: Text("Backups appear here after your first import or edit."))
                } else if let backups {
                    Table(backups, selection: $selection) {
                        TableColumn("Saved") { b in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.backupDate(b.date)).monospacedDigit()
                                Text(RelativeDateTimeFormatter().localizedString(for: b.date, relativeTo: .now)).appFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                        TableColumn("Transactions") { b in
                            if let n = b.transactions { Text("\(n)").monospacedDigit() }
                            else { Text(b.problem ?? "Can't read").foregroundStyle(Color.negative).help(b.problem ?? "") }
                        }
                        .width(min: 90, ideal: 110)
                    }
                    .contextMenu(forSelectionType: AppModel.BackupInfo.ID.self) { _ in
                    } primaryAction: { ids in
                        if let id = ids.first, let b = backups.first(where: { $0.id == id }) { restore(b) }
                    }
                } else {
                    ProgressView("Reading backups…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minHeight: 260)
            Text("Your current data (\(model.data.transactions.count) transactions) is backed up first, and ⌘Z undoes the restore.")
                .appFont(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.open(DataStore.backups) }
                    .disabled(backups?.isEmpty ?? true)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Restore") { if let b = selected { restore(b) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selected?.transactions == nil)
            }
        }
        .padding(20)
        .frame(width: 520, height: 480)
        .task { backups = await model.loadBackups() }
    }

    private var selected: AppModel.BackupInfo? { backups?.first { $0.id == selection } }

    private func restore(_ b: AppModel.BackupInfo) {
        guard b.transactions != nil else { return }
        dismiss()
        Task { await model.restore(b) }
    }
}
