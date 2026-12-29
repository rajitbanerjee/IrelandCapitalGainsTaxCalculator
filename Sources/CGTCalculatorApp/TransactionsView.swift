import SwiftUI
import CGTEngine

enum TxFilter: String, CaseIterable, Identifiable {
    case all = "All", buys = "Buys", sells = "Sales", attention = "Needs attention"
    var id: String { rawValue }
}

struct TransactionsView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var filter: TxFilter = .all
    @State private var selection = Set<Tx.ID>()
    @State private var sortOrder = [KeyPathComparator(\Tx.time, order: .reverse)]
    @State private var fxSheet: Set<String>?
    @State private var confirmDelete: Set<String>?

    func needsAttention(_ t: Tx) -> Bool {
        t.kind == .other || ((t.kind == .buy || t.kind == .sell) && model.eur(t) == nil)
    }

    var body: some View {
        @Bindable var model = model
        let q = search.lowercased()
        let rows = model.data.transactions
            .filter { q.isEmpty || $0.ticker.lowercased().contains(q) || $0.isin.lowercased().contains(q)
                || $0.name.lowercased().contains(q) || $0.action.lowercased().contains(q) }
            .filter {
                switch filter {
                case .all: return true
                case .buys: return $0.kind == .buy
                case .sells: return $0.kind == .sell
                case .attention: return needsAttention($0)
                }
            }
            .sorted(using: sortOrder)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Picker("Show", selection: $filter) {
                    ForEach(TxFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 420)
                Spacer()
                Text("\(rows.count) of \(model.data.transactions.count)").foregroundStyle(.secondary).monospacedDigit()
                    .frame(minWidth: 90, alignment: .trailing)
                Button("Add Transaction…") { model.addPrefill = nil; model.showAdd = true }
            }
            .padding(.horizontal).padding(.vertical, 10)
            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Date (UTC)", value: \.time) { t in Text(Fmt.date(t.time)) }.width(min: 110, ideal: 125)
                TableColumn("Action", value: \.action) { t in Text(t.action).foregroundStyle(t.kind == .other ? Color.caution : .primary) }
                TableColumn("Ticker", value: \.ticker) { t in Text(t.ticker).fontWeight(.medium) }.width(min: 50, ideal: 65)
                TableColumn("Name", value: \.name) { t in NameCell(name: t.name, excluded: model.data.treatments[t.isin] == .excluded) }
                TableColumn("Shares", value: \.shares) { t in Text(Fmt.num(t.shares)).monospacedDigit() }
                TableColumn("Total", value: \.total) { t in Text("\(Fmt.num(t.total, 2)) \(t.totalCurrency)").monospacedDigit() }
                TableColumn("FX to EUR") { t in
                    let text = fxText(t)
                    if text == "missing" && model.busy {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Fetching…").foregroundStyle(.secondary)
                        }
                        .help("Fetching the ECB rate")
                    } else {
                        Text(text).monospacedDigit()
                            .foregroundStyle(t.fxToEUR != nil ? Color.info : (text == "missing" ? Color.negative : .secondary))
                            .help(t.fxToEUR != nil ? "Your rate" : text == "missing" ? "No ECB rate yet. Use Data → Fetch Missing Exchange Rates." : "ECB reference rate")
                    }
                }
                TableColumn("EUR") { t in
                    let e = model.eur(t)
                    Text(t.kind == .buy || t.kind == .sell ? Fmt.eur(e) : "").monospacedDigit()
                        .foregroundStyle(e == nil ? Color.negative : .primary)
                }
            }
            .contextMenu(forSelectionType: Tx.ID.self) { ids in
                if !ids.isEmpty {
                    let isins = Set(model.data.transactions.filter { ids.contains($0.id) }.map(\.isin))
                    let allExcluded = isins.allSatisfy { model.data.treatments[$0] == .excluded }
                    Button("Set FX Rate…") { fxSheet = ids }
                    Button("Use ECB Rate") { model.setFX(ids, rate: nil) }
                    Divider()
                    if allExcluded {
                        Button("Include in CGT") { model.setTreatment(isins: isins, .cgt) }
                    } else {
                        Button("Exclude from CGT (Fund / ETF)") { model.setTreatment(isins: isins, .excluded) }
                    }
                    Divider()
                    Button("Delete…", role: .destructive) { confirmDelete = ids }
                }
            }
            .onDeleteCommand { if !selection.isEmpty { confirmDelete = selection } }
            // Keep the table in place when nothing matches, so headers and column widths don't jump.
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView(filter == .attention ? "Nothing needs attention" : "No matching transactions",
                                           systemImage: filter == .attention ? "checkmark.circle" : "magnifyingglass")
                        .allowsHitTesting(false)
                }
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Ticker, ISIN, name or action")
        .sheet(isPresented: Binding(get: { fxSheet != nil }, set: { if !$0 { fxSheet = nil } })) {
            FXSheet(ids: fxSheet ?? []) { fxSheet = nil }
        }
        .confirmationDialog("Delete \(confirmDelete?.count ?? 0) transaction(s)?",
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let ids = confirmDelete { model.delete(ids); selection.subtract(ids) }
                confirmDelete = nil
            }
        } message: {
            Text("This changes your CGT figures. You can undo it straight away, and a backup is saved first.")
        }
    }

    func fxText(_ t: Tx) -> String {
        if t.totalCurrency == "EUR" { return "" }
        if let r = t.fxToEUR { return Fmt.num(r, 6) }   // your rate, as entered
        if let r = model.data.fx.rate(t.totalCurrency, on: t.time) { return String(format: "%.4f", r) }
        return "missing"
    }
}

struct FXSheet: View {
    @Environment(AppModel.self) private var model
    let ids: Set<String>
    let done: () -> Void
    @State private var rate: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Set FX rate for \(ids.count) transaction(s)").appFont(.headline)
            Text("EUR per 1 unit of the transaction's Total currency (e.g. 1 GBP = 1.1469 EUR). Leave empty to use the ECB rate.")
                .appFont(.callout).foregroundStyle(.secondary)
            TextField("EUR per unit", value: $rate, format: .number.precision(.fractionLength(0...8)))
            HStack {
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.setFX(ids, rate: (rate ?? 0) > 0 ? rate : nil); done()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 420)
    }
}

struct AddTransactionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var prefill: (isin: String, ticker: String)? = nil
    @State private var kind: TxKind = .buy
    @State private var date = Date()
    @State private var isin = ""
    @State private var ticker = ""
    @State private var name = ""
    @State private var shares: Double?
    @State private var total: Double?
    @State private var currency = "EUR"
    @State private var fx: Double?

    var valid: Bool {
        isin.trimmingCharacters(in: .whitespaces).count >= 12 && (shares ?? 0) > 0 && (total ?? -1) >= 0
            && currency.count == 3
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add transaction").appFont(.headline)
            Text("For trades not in a Trading 212 export (e.g. another broker, shares transferred in). Total must include all fees for a buy and be net of fees for a sale.")
                .appFont(.callout).foregroundStyle(.secondary)
            Form {
                Picker("Type", selection: $kind) {
                    Text("Buy").tag(TxKind.buy); Text("Sell").tag(TxKind.sell)
                }.pickerStyle(.segmented)
                LabeledContent("Date & time (UTC)") { ISODatePicker(label: "Date and time", date: $date, includeTime: true, timeZone: IrishDates.utc) }
                TextField("ISIN", text: $isin)
                TextField("Ticker", text: $ticker)
                TextField("Name", text: $name)
                TextField("No. of shares", value: $shares, format: .number.precision(.fractionLength(0...10)))
                TextField("Total", value: $total, format: .number.precision(.fractionLength(0...4)))
                TextField("Currency (Total)", text: $currency)
                if currency.uppercased() != "EUR" {
                    TextField("FX: EUR per unit (optional, else ECB)", value: $fx, format: .number.precision(.fractionLength(0...8)))
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    let ccy = currency.uppercased().trimmingCharacters(in: .whitespaces)
                    model.add(Tx(
                        id: "MANUAL|\(UUID().uuidString)", seq: 0,
                        action: kind == .buy ? "Manual buy" : "Manual sell", kind: kind, time: date,
                        isin: isin.uppercased().trimmingCharacters(in: .whitespaces),
                        ticker: ticker, name: name, brokerID: "MANUAL", shares: shares ?? 0, total: total ?? 0,
                        totalCurrency: ccy, fxToEUR: ccy == "EUR" ? nil : fx, source: "Manual"))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }
        .padding(20).frame(width: 480)
        .onAppear {
            if let p = prefill { isin = p.isin; ticker = p.ticker }
        }
    }
}
