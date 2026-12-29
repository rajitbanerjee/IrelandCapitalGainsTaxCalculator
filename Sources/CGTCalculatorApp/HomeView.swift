import SwiftUI
import AppKit
import CGTEngine

/// Built-in guide: setup progress, how-to steps, what each screen does, and the rules applied.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Binding var pane: Pane?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                progress
                section("Every time you trade", icon: "arrow.triangle.2.circlepath") {
                    StepRow(n: 1, title: "Export from Trading 212",
                            text: "In the Trading 212 app or website open History → Export (⤓). Pick a date range covering your new trades. Overlapping earlier exports is fine. Include orders; dividends, deposits and interest are ignored automatically.")
                    StepRow(n: 2, title: "Drop the CSV onto this window",
                            text: "Or use Import CSV (⌘O). Rows already imported are skipped, so you never need to trim the file.")
                    StepRow(n: 3, title: "Let exchange rates load",
                            text: "Trades not settled in EUR are converted using the ECB reference rate for the trade date. This happens automatically; the status bar shows progress.")
                    StepRow(n: 4, title: "Review Checks, then Dashboard",
                            text: "Fix anything red in Checks first (missing buys, missing FX, unrecognised events). Then read your CGT due on the Dashboard.")
                    StepRow(n: 5, title: "Pay and record it",
                            text: "Pay through Revenue myAccount or ROS. Then type the amount and date into Payments & filing on the Dashboard so the balance stays right.")
                }
                deadlines
                section("What each screen does", icon: "rectangle.3.group") {
                    ScreenRow(pane: .dashboard, text: "CGT for the selected year, what's due by 15 Dec and 31 Jan, losses carried forward, the full calculation and your payment records.", go: go)
                    ScreenRow(pane: .disposals, text: "Every sale with proceeds, matched cost and gain/loss. Select a sale to see exactly which purchases it was matched against.", go: go)
                    ScreenRow(pane: .holdings, text: "Shares you still own, lot by lot, with their EUR cost. These are what future sales will be matched against.", go: go)
                    ScreenRow(pane: .transactions, text: "All imported trades. Right-click to set an FX rate, exclude an ISIN (e.g. an Irish ETF), or delete a row. Add trades from elsewhere with Add Transaction…", go: go)
                    ScreenRow(pane: .checks, text: "Problems that would make the figures wrong. Aim for no red items before relying on a year.", go: go)
                }
                section("How the tax is worked out", icon: "function") {
                    Bullet("Shares are matched by ISIN. Shares bought in the 4 weeks before a sale are matched first; everything else is first-in, first-out (FIFO), not average cost.")
                    Bullet("If you sell at a loss and buy the same share back within 4 weeks, that loss is ring-fenced: it can only reduce a later gain on the shares you bought back.")
                    Bullet("Trading 212's Total already includes stamp duty, PTM levy and FX fees, so it's used as-is (never added twice).")
                    Bullet("Each year: gains − current-year losses − losses brought forward − €\(Int(model.data.settings.annualExemption)) exemption = taxable gain. Unused losses carry forward indefinitely.")
                    Bullet("Rates by sale date: \(rateText). Change them in Settings (⌘,).")
                    Bullet("Irish/EU funds and ETFs (e.g. VUAG) are under exit tax, not CGT. Mark them Excluded in Transactions.")
                }
                section("Tips", icon: "lightbulb") {
                    Bullet("Bought shares outside Trading 212, or transferred them in? Add the purchase with Add Transaction… or sales will show as unmatched.")
                    Bullet("Report losses on your return even when no tax is due. That's what lets you carry them forward.")
                    Bullet("Export (⌘E) gives CSV files for your records or an accountant.")
                    Bullet("Your data is saved in \(model.dataDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")). To protect it, choose a cloud-synced folder in Settings (⌘,). A backup is made before every import or delete, and ⌥⌘Z undoes the last change.")
                    Bullet("Shortcuts: ⌘O import, ⌘E export, ⌘1 to ⌘6 switch screens, ⌘? opens this guide.")
                }
                Text("This app is a calculation aid, not tax advice. Check unusual items (corporate actions, transfers, funds) with Revenue guidance or a tax adviser before filing.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    func go(_ p: Pane) { pane = p }

    var rateText: String {
        model.data.settings.rates.sorted { $0.fromDay < $1.fromDay }.enumerated().map { i, r in
            (i == 0 ? "\(Fmt.pct(r.rate))" : "\(Fmt.pct(r.rate)) from \(r.fromDay)")
        }.joined(separator: ", ")
    }

    // MARK: Pieces

    var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(AppInfo.name).font(.largeTitle.bold())
                Text("Capital Gains Tax for your Trading 212 shares. FIFO, 4-week rules, losses and deadlines worked out for you.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    var progress: some View {
        let hasData = !model.data.transactions.isEmpty
        let errors = model.report.checks.filter { $0.severity == .error }.count
        let year = IrishDates.year(Date())
        let y = model.report.years.first { $0.year == year }
        return section("Getting started", icon: "checklist") {
            ProgressRow(done: hasData,
                        title: hasData ? "History imported: \(model.data.transactions.count) transactions" : "Import your history",
                        text: hasData ? "Import new Trading 212 exports whenever you trade."
                                      : "First time: import your full history (all Trading 212 exports, plus a CSV of any older trades), then new exports as you trade.") {
                VStack(alignment: .trailing, spacing: 6) {
                    Button("Import CSV…") { model.showImporter = true }
                    if !hasData {
                        Button("Open Data Folder…") { model.chooseDataFolder() }
                            .help("Restore from a synced folder (e.g. Google Drive) on a new Mac")
                    }
                }
            }
            ProgressRow(done: hasData && errors == 0,
                        title: !hasData ? "Review checks" : (errors == 0 ? "No problems found" : "\(errors) problem(s) to fix"),
                        text: "Missing purchases or exchange rates make the figures unreliable.") {
                Button("Open Checks") { go(.checks) }.disabled(!hasData)
            }
            ProgressRow(done: hasData && y != nil,
                        title: y.map { "\(String(year)): CGT \(Fmt.eur($0.totalTax)) · losses c/f \(Fmt.eur($0.computation.lossesCarriedForward))" } ?? "See your CGT",
                        text: "Dashboard shows the full calculation and lets you record payments.") {
                Button("Open Dashboard") { go(.dashboard) }.disabled(!hasData)
            }
        }
    }

    var deadlines: some View {
        let y = IrishDates.year(Date())
        return section("Key dates for \(String(y))", icon: "calendar") {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow { Text("15 Dec \(String(y))").bold(); Text("Pay CGT on gains from sales made 1 Jan – 30 Nov \(String(y)).") }
                GridRow { Text("31 Jan \(String(y + 1))").bold(); Text("Pay CGT on gains from sales made in December \(String(y)).") }
                GridRow { Text("31 Oct \(String(y + 1))").bold(); Text("File your return (Form 11, or CG1 if you're not a Form 11 filer) reporting \(String(y)) gains and losses.") }
            }
            Text("Late payment brings interest and possible surcharges. The Dashboard splits what you owe between the two payment dates.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    func section<C: View>(_ title: String, icon: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 12, content: content)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

private struct StepRow: View {
    let n: Int, title: String, text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.headline).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(Color.accentColor, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct ProgressRow<A: View>: View {
    let done: Bool, title: String, text: String
    @ViewBuilder let action: () -> A
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title2).foregroundStyle(done ? .green : .secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            action()
        }
    }
}

private struct ScreenRow: View {
    let pane: Pane, text: String, go: (Pane) -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: pane.icon).font(.title3).frame(width: 26).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                Button(pane.rawValue) { go(pane) }.buttonStyle(.link).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct Bullet: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•").foregroundStyle(.secondary)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
