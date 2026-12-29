import SwiftUI
import CGTEngine

// MARK: - Disposals

struct DisposalsView: View {
    @Environment(AppModel.self) private var model
    @State private var year: Int = 0 // 0 = all
    @State private var selection: Disposal.ID?
    @State private var sortOrder = [KeyPathComparator(\Disposal.time, order: .reverse)]

    var body: some View {
        let all = model.report.disposals
        let rows = all.filter { year == 0 || $0.taxYear == year }.sorted(using: sortOrder)
        VSplitView {
            VStack(alignment: .leading) {
                HStack {
                    Picker("Tax year", selection: $year) {
                        Text("All").tag(0)
                        ForEach(Array(Set(all.map(\.taxYear))).sorted(by: >), id: \.self) { Text(String($0)).tag($0) }
                    }.frame(width: 180)
                    Spacer()
                    let cgt = rows.filter(\.countsForCGT)
                    Text("\(rows.count) disposals · net \(Fmt.eur(cgt.reduce(0) { $0 + ($1.allowable ?? 0) }))")
                        .foregroundStyle(.secondary)
                }
                .padding([.horizontal, .top])
                Table(rows, selection: $selection, sortOrder: $sortOrder) {
                    TableColumn("Date", value: \.time) { d in Text(Fmt.date(d.time)) }.width(min: 110, ideal: 125)
                    TableColumn("Ticker", value: \.ticker) { d in Text(d.ticker).fontWeight(.medium) }.width(min: 50, ideal: 65)
                    TableColumn("Name", value: \.name) { d in Text(d.name).foregroundStyle(.secondary) }
                    TableColumn("Shares", value: \.shares) { d in Text(Fmt.num(d.shares)).monospacedDigit() }
                    TableColumn("Proceeds", value: \.sortProceeds) { d in Text(Fmt.eur(d.proceedsEUR)).monospacedDigit() }
                    TableColumn("Cost", value: \.sortCost) { d in Text(Fmt.eur(d.costEUR)).monospacedDigit() }
                    TableColumn("Gain/(loss)", value: \.sortGain) { d in Text(Fmt.eur(d.allowable)).foregroundStyle(d.countsForCGT ? Color.gain(d.allowable) : .secondary).monospacedDigit() }
                    TableColumn("Flags") { d in
                        Text(Tags.disposal(d).joined(separator: " · "))
                            .foregroundStyle(d.unmatchedShares > 0 || d.gain == nil ? .red : .secondary)
                            .help(d.notes.isEmpty ? "No flags" : d.notes.joined(separator: "\n"))
                    }
                    .width(min: 110, ideal: 170)
                }
            }
            .frame(minHeight: 250)
            DisposalDetail(d: all.first { $0.id == selection })
                .frame(minHeight: 160, idealHeight: 220)
        }
    }
}

struct DisposalDetail: View {
    let d: Disposal?
    var body: some View {
        if let d {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(d.ticker): \(d.name)  ·  \(d.isin)").font(.headline)
                HStack(spacing: 24) {
                    Text("Proceeds \(Fmt.eur(d.proceedsEUR))")
                    Text("Matched cost \(Fmt.eur(d.costEUR))")
                    Text("Gain/(loss) \(Fmt.eur(d.gain))")
                    if d.restrictedLoss > 0 { Text("Ring-fenced \(Fmt.eur(d.restrictedLoss))").foregroundStyle(.orange) }
                    if d.restrictedLossUsed > 0 { Text("Ring-fenced loss used \(Fmt.eur(d.restrictedLossUsed))").foregroundStyle(.orange) }
                    Text("Counts for year \(Fmt.eur(d.allowable))").fontWeight(.semibold)
                }.monospacedDigit()
                if !d.notes.isEmpty {
                    Text(d.notes.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Table(d.allocations.map { AllocRow(a: $0) }) {
                    TableColumn("Bought") { r in Text(Fmt.date(r.a.buyTime)) }
                    TableColumn("Shares matched") { r in Text(Fmt.num(r.a.shares)).monospacedDigit() }
                    TableColumn("Cost / share") { r in Text(r.a.unitCostEUR.map { String(format: "€%.4f", $0) } ?? "-").monospacedDigit() }
                    TableColumn("Cost") { r in Text(Fmt.eur(r.a.costEUR)).monospacedDigit() }
                    TableColumn("Rule") { r in Text(r.a.withinFourWeeksBefore ? "Bought ≤4 weeks before (matched first)" : "FIFO") }
                }
            }
            .padding()
        } else {
            Text("Select a disposal to see which purchases it was matched against.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
    var body: some View {
        let lots = model.report.holdings.sorted(using: sortOrder)
        VStack(alignment: .leading) {
            Text("Open FIFO lots · total cost \(Fmt.eur(lots.reduce(0) { $0 + ($1.costEUR ?? 0) }))")
                .foregroundStyle(.secondary).padding([.horizontal, .top])
            Table(lots, sortOrder: $sortOrder) {
                TableColumn("Ticker", value: \.ticker) { l in Text(l.ticker).fontWeight(.medium) }.width(min: 50, ideal: 65)
                TableColumn("Name", value: \.name) { l in Text(l.name) }
                TableColumn("ISIN", value: \.isin) { l in Text(l.isin).font(.system(.body, design: .monospaced)) }
                TableColumn("Bought", value: \.buyTime) { l in Text(Fmt.date(l.buyTime)) }
                TableColumn("Shares left", value: \.shares) { l in Text(Fmt.num(l.shares)).monospacedDigit() }
                TableColumn("Cost / share") { l in Text(l.unitCostEUR.map { String(format: "€%.4f", $0) } ?? "-").monospacedDigit() }
                TableColumn("Cost", value: \.sortCost) { l in Text(Fmt.eur(l.costEUR)).monospacedDigit() }
                TableColumn("Tax") { l in
                    if model.data.treatments[l.isin] == .excluded { Text("Excluded").foregroundStyle(.secondary) }
                }.width(min: 55, ideal: 65)
            }
        }
    }
}

// MARK: - Checks

struct ChecksView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        List(model.report.checks) { c in
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon(c.severity)).foregroundStyle(color(c.severity)).font(.title3)
                    .accessibilityLabel(label(c.severity))
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.title).font(.headline)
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
        switch s { case .error: .red; case .warning: .orange; case .info: .green }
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
