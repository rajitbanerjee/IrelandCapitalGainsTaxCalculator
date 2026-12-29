import SwiftUI
import CGTEngine

// MARK: - Disposals

struct DisposalsView: View {
    @Environment(AppModel.self) private var model
    @State private var year: Int = 0 // 0 = all
    @State private var selection: Disposal.ID?
    /// Hidden until a sale is selected, so the screen opens calm and full-width.
    @State private var showDetails = false
    @State private var sortOrder = [KeyPathComparator(\Disposal.time, order: .reverse)]
    @State private var search = ""

    var body: some View {
        let all = model.report.disposals
        let rows = all.filter { (year == 0 || $0.taxYear == year) && matches(search, $0.ticker, $0.name, $0.isin) }
            .sorted(using: sortOrder)
        let net = rows.filter(\.countsForCGT).reduce(0) { $0 + ($1.allowable ?? 0) }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Picker("Tax year", selection: $year) {
                    Text("All years").tag(0)
                    ForEach(Array(Set(all.map(\.taxYear))).sorted(by: >), id: \.self) { Text(String($0)).tag($0) }
                }
                .fixedSize()
                Spacer()
                Text("\(rows.count) sales").foregroundStyle(.secondary)
                Text("Net \(Fmt.eur(net))").appFont(.headline).foregroundStyle(Color.gain(net))
            }
            .padding(.horizontal).padding(.vertical, 10)
            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Date (Irish time)", value: \.time) { d in Text(Fmt.date(d.time)) }.width(min: 110, ideal: 130)
                TableColumn("Ticker", value: \.ticker) { d in Text(d.ticker).fontWeight(.semibold) }.width(min: 55, ideal: 70)
                TableColumn("Name", value: \.name) { d in Text(d.name).foregroundStyle(.secondary) }
                TableColumn("Shares", value: \.shares) { d in Text(Fmt.num(d.shares)).monospacedDigit() }
                TableColumn("Proceeds", value: \.sortProceeds) { d in Text(Fmt.eur(d.proceedsEUR)).monospacedDigit() }
                TableColumn("Cost", value: \.sortCost) { d in Text(Fmt.eur(d.costEUR)).monospacedDigit() }
                TableColumn("Gain / (loss)", value: \.sortGain) { d in
                    Text(Fmt.eur(d.allowable)).fontWeight(.medium).monospacedDigit()
                        .foregroundStyle(d.countsForCGT ? Color.gain(d.allowable) : .secondary)
                }
                TableColumn("Flags") { d in
                    HStack(spacing: 4) {
                        ForEach(Tags.disposal(d), id: \.self) { t in
                            Tag(text: t, tint: (t == "Unmatched shares" || t == "Missing FX") ? .negative : .caution)
                        }
                    }
                    .help(d.notes.isEmpty ? "No flags" : d.notes.joined(separator: "\n"))
                }
                .width(min: 90, ideal: 150)
            }
        }
        .overlay {
            if rows.isEmpty && !search.isEmpty {
                ContentUnavailableView.search(text: search).allowsHitTesting(false)
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Ticker, name or ISIN")
        .inspector(isPresented: $showDetails) {
            DisposalInspector(d: all.first { $0.id == selection })
                .inspectorColumnWidth(min: 300, ideal: 360, max: 520)
        }
        .toolbar {
            ToolbarItem {
                Button { showDetails.toggle() } label: { Label("Details", systemImage: "sidebar.trailing") }
                    .help("Show or hide sale details")
            }
        }
        .onChange(of: selection) { _, new in if new != nil { showDetails = true } }
    }
}

/// Right-hand inspector for one sale: headline figures and the purchases it was matched with.
struct DisposalInspector: View {
    let d: Disposal?

    var body: some View {
        if let d {
            ScrollView { DisposalInspectorContent(d: d) }
        } else {
            ContentUnavailableView("Select a sale", systemImage: "cursorarrow.click",
                                   description: Text("See its figures and which purchases it was matched with."))
        }
    }
}

struct DisposalInspectorContent: View {
    let d: Disposal

    var body: some View {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sale").appFont(.caption).foregroundStyle(.secondary).textCase(.uppercase)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(d.ticker).appFont(.title)
                            if d.treatment == .excluded { Tag(text: "Excluded", tint: .gray) }
                        }
                        Text(d.name).foregroundStyle(.secondary)
                        Text("\(Fmt.date(d.time))  ·  \(Fmt.num(d.shares)) shares").appFont(.callout).foregroundStyle(.secondary)
                    }

                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow {
                            StatTile(title: "Proceeds", value: Fmt.eur(d.proceedsEUR))
                            StatTile(title: "Cost", value: Fmt.eur(d.costEUR))
                        }
                        GridRow {
                            StatTile(title: "Gain / (loss)", value: Fmt.eur(d.gain), tint: Color.gain(d.gain))
                            StatTile(title: "Counts for \(String(d.taxYear))", value: Fmt.eur(d.countsForCGT ? d.allowable : 0),
                                     tint: d.countsForCGT ? Color.gain(d.allowable) : .secondary)
                        }
                    }

                    if d.restrictedLoss > 0 || d.restrictedLossUsed > 0 || !Tags.disposal(d).isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(d.notes, id: \.self) { n in
                                Label(n, systemImage: "info.circle").appFont(.callout)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.caution.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Matched purchases").appFont(.title3)
                        ForEach(Array(d.allocations.enumerated()), id: \.offset) { _, a in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(Fmt.date(a.buyTime)).appFont(.headline)
                                    Spacer()
                                    if a.withinFourWeeksBefore { Tag(text: "4-week rule", tint: .caution) } else { Tag(text: "FIFO") }
                                }
                                HStack {
                                    Text("\(Fmt.num(a.shares)) × \(a.unitCostEUR.map { String(format: "€%.4f", $0) } ?? "-")")
                                        .foregroundStyle(.secondary).monospacedDigit()
                                    Spacer()
                                    Text(Fmt.eur(a.costEUR)).fontWeight(.medium).monospacedDigit()
                                }
                            }
                            .padding(12)
                            .background(.background, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator))
                        }
                        if d.allocations.isEmpty {
                            Text("No purchases matched.").foregroundStyle(Color.negative)
                        }
                    }
                }
                .padding(18)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var tint: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).appFont(.caption).foregroundStyle(.secondary)
            Text(value).appFont(.statSmall).foregroundStyle(tint).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

struct AllocRow: Identifiable {
    let id = UUID()
    let a: Allocation
}

// MARK: - Holdings

struct HoldingsView: View {
    @Environment(AppModel.self) private var model
    @State private var sortOrder = [KeyPathComparator(\Lot.ticker)]
    @State private var search = ""
    var body: some View {
        let lots = model.report.holdings.filter { matches(search, $0.ticker, $0.name, $0.isin) }.sorted(using: sortOrder)
        VStack(alignment: .leading) {
            Text("\(lots.count) open lots · total cost \(Fmt.eur(lots.reduce(0) { $0 + ($1.costEUR ?? 0) }))")
                .foregroundStyle(.secondary).padding([.horizontal, .top])
            Table(lots, sortOrder: $sortOrder) {
                TableColumn("Ticker", value: \.ticker) { l in Text(l.ticker).fontWeight(.medium) }.width(min: 50, ideal: 65)
                TableColumn("Name", value: \.name) { l in NameCell(name: l.name, excluded: model.data.treatments[l.isin] == .excluded) }
                TableColumn("ISIN", value: \.isin) { l in Text(l.isin).appFont(.mono) }
                TableColumn("Bought (Irish time)", value: \.buyTime) { l in Text(Fmt.date(l.buyTime)) }
                TableColumn("Shares left", value: \.shares) { l in Text(Fmt.num(l.shares)).monospacedDigit() }
                TableColumn("Cost / share") { l in Text(l.unitCostEUR.map { String(format: "€%.4f", $0) } ?? "-").monospacedDigit() }
                TableColumn("Cost", value: \.sortCost) { l in Text(Fmt.eur(l.costEUR)).monospacedDigit() }
            }
            .overlay {
                if lots.isEmpty {
                    Group {
                        if search.isEmpty { ContentUnavailableView("No shares held", systemImage: "tray") }
                        else { ContentUnavailableView.search(text: search) }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Ticker, name or ISIN")
    }
}

/// Case-insensitive match of `query` against any of the given fields (empty query matches everything).
func matches(_ query: String, _ fields: String...) -> Bool {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard !q.isEmpty else { return true }
    return fields.contains { $0.localizedCaseInsensitiveContains(q) }
}

// MARK: - Checks

struct ChecksView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        List(model.report.checks) { c in
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon(c.severity)).foregroundStyle(color(c.severity)).appFont(.title3)
                    .accessibilityLabel(label(c.severity))
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.title).appFont(.headline)
                    Text(c.detail).foregroundStyle(.secondary).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if let action = c.action { fixButton(action) }
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder func fixButton(_ a: CheckAction) -> some View {
        switch a {
        case .addTransaction(let isin, let ticker):
            Button("Add Purchase…") { model.addPrefill = (isin, ticker); model.showAdd = true }
        case .fetchFX:
            Button("Fetch Rates") { Task { await model.fetchFX() } }.disabled(model.busy)
        case .exclude(let isins):
            Button(isins.count == 1 ? "Exclude from CGT" : "Exclude All \(isins.count)") { model.setTreatment(isins: Set(isins), .excluded) }
        }
    }

    func icon(_ s: Severity) -> String {
        switch s { case .error: "xmark.octagon.fill"; case .warning: "exclamationmark.triangle.fill"; case .info: "checkmark.circle.fill" }
    }
    func color(_ s: Severity) -> Color {
        switch s { case .error: .negative; case .warning: .caution; case .info: .positive }
    }
    func label(_ s: Severity) -> String {
        switch s { case .error: "Error"; case .warning: "Warning"; case .info: "OK" }
    }
}

extension Disposal {
    var sortProceeds: Double { proceedsEUR ?? 0 }
    var sortCost: Double { costEUR ?? 0 }
    var sortGain: Double { allowable ?? 0 }
}

extension Lot {
    var sortCost: Double { costEUR ?? 0 }
}

// MARK: - Short labels for table cells (full text is in tooltips / detail panes)

enum Tags {
    static func year(_ y: YearSummary) -> [String] {
        var t: [String] = []
        if y.incomplete { t.append("Incomplete") }
        if y.notes.contains(where: { $0.contains("4-week") }) { t.append("4-week rule") }
        if y.excludedCount > 0 { t.append("\(y.excludedCount) excluded") }
        return t
    }

    static func disposal(_ d: Disposal) -> [String] {
        var t: [String] = []
        if d.unmatchedShares > 0 { t.append("Unmatched shares") }
        if d.proceedsEUR == nil || (d.costEUR == nil && d.unmatchedShares == 0) { t.append("Missing FX") }
        if d.treatment == .excluded { t.append("Excluded") }
        if d.restrictedLoss > 0 { t.append("Loss ring-fenced") }
        if d.restrictedLossUsed > 0 { t.append("Ring-fenced loss used") }
        if d.allocations.contains(where: { $0.withinFourWeeksBefore }) && d.allocations.count > 1 { t.append("4-week match") }
        return t
    }
}

/// Share name with an "Excluded" tag when the ISIN is outside CGT (shown only when it applies).
struct NameCell: View {
    let name: String
    let excluded: Bool
    var body: some View {
        HStack(spacing: 6) {
            Text(name).foregroundStyle(.secondary).lineLimit(1)
            if excluded { Tag(text: "Excluded", tint: .gray).help("Not part of CGT (e.g. a fund or ETF under exit tax)") }
        }
    }
}

struct Tag: View {
    let text: String
    var tint: Color = .accentColor
    var body: some View {
        Text(text).appFont(.caption).fontWeight(.medium)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint == .gray ? Color.secondary : tint)
    }
}
