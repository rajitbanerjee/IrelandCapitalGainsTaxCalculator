import SwiftUI
import AppKit
import CGTEngine

/// Built-in guide: setup progress first, then short visual steps. Details are collapsed by default.
struct HomeView: View {
    @Binding var pane: Pane?
    var body: some View { ScrollView { HomeContent(pane: $pane) } }
}

struct HomeContent: View {
    @Environment(AppModel.self) private var model
    @Binding var pane: Pane?

    var body: some View {
            VStack(alignment: .leading, spacing: 28) {
                header
                progress
                steps
                dates
                details
                Text("Calculation aid, not tax advice. Check unusual items with Revenue guidance or a tax adviser.")
                    .appFont(.caption).foregroundStyle(.secondary)
            }
            .padding(32)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
    }

    func go(_ p: Pane) { pane = p }

    // MARK: Header

    var header: some View {
        HStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 4) {
                Text(AppInfo.name).appFont(.largeTitle)
                Text("Your Irish CGT, worked out from Trading 212 exports.")
                    .appFont(.title3).fontWeight(.regular).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Status

    var progress: some View {
        let hasData = !model.data.transactions.isEmpty
        let errors = model.errorCount
        let year = IrishDates.year(Date())
        let y = model.report.years.first { $0.year == year }
        return HStack(spacing: 14) {
            StatusCard(done: hasData, icon: "square.and.arrow.down",
                       title: hasData ? "\(model.data.transactions.count) trades" : "Import trades",
                       subtitle: hasData ? "History imported" : "Start here") {
                Button(hasData ? "Import More…" : "Import CSV…") { model.showImporter = true }
                    .buttonStyle(.borderedProminent)
                if !hasData {
                    Button("Open Data Folder…") { model.chooseDataFolder() }
                        .help("Restore from a synced folder (e.g. Google Drive) on a new Mac")
                }
            }
            StatusCard(done: hasData && errors == 0, icon: "checkmark.shield",
                       title: !hasData ? "Checks" : (errors == 0 ? "All clear" : "\(errors) to fix"),
                       subtitle: "Missing buys or FX rates") {
                Button("Open Checks") { go(.checks) }.disabled(!hasData)
            }
            StatusCard(done: hasData && y != nil, icon: "eurosign.circle",
                       title: y.map { Fmt.whole($0.totalTax) } ?? "CGT due",
                       subtitle: "CGT for \(String(year))") {
                Button("Open Dashboard") { go(.dashboard) }.disabled(!hasData)
            }
        }
    }

    // MARK: Steps

    var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("After you trade", icon: "arrow.triangle.2.circlepath")
            HStack(alignment: .top, spacing: 14) {
                StepCard(n: 1, icon: "arrow.down.doc", title: "Export", text: "Trading 212 → History → Export")
                StepCard(n: 2, icon: "hand.draw", title: "Drop", text: "Drag the CSV onto this window")
                StepCard(n: 3, icon: "checkmark.shield", title: "Check", text: "Fix anything in Checks")
                StepCard(n: 4, icon: "eurosign.circle", title: "Pay", text: "Pay on ROS, then record it")
            }
            .fixedSize(horizontal: false, vertical: true) // equal-height cards
        }
    }

    // MARK: Dates

    var dates: some View {
        let y = IrishDates.year(Date())
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Key dates", icon: "calendar")
            HStack(spacing: 14) {
                DateTile(date: "15 Dec \(String(y))", text: "Pay for Jan–Nov sales")
                DateTile(date: "31 Jan \(String(y + 1))", text: "Pay for December sales")
                DateTile(date: "31 Oct \(String(y + 1))", text: "File your CG1")
            }
        }
    }

    // MARK: Collapsible detail

    var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("More help", icon: "questionmark.circle")
            VStack(alignment: .leading, spacing: 0) {
                Disclosure("How the tax is worked out") {
                    Bullet("Shares are matched by ISIN: purchases in the 4 weeks before a sale first, then oldest first (FIFO).")
                    Bullet("Sell at a loss and re-buy within 4 weeks: that loss only counts against those re-bought shares.")
                    Bullet("Each year: gains − losses − losses brought forward − €\(Int(model.data.settings.annualExemption)) exemption = taxable.")
                    Bullet("Rates by sale date: \(rateText). Change in Settings.")
                    Bullet("Trading 212's Total already includes fees, so fees are never added twice.")
                    Bullet("Funds and ETFs (e.g. Irish-domiciled) are under exit tax. Mark them Excluded.")
                }
                Divider()
                Disclosure("What each screen does") {
                    ScreenRow(pane: .dashboard, text: "Tax due, payment dates, losses carried forward", go: go)
                    ScreenRow(pane: .disposals, text: "Every sale and what it was matched with", go: go)
                    ScreenRow(pane: .holdings, text: "Shares you still own and their cost", go: go)
                    ScreenRow(pane: .transactions, text: "All trades; set FX, exclude, add or delete", go: go)
                    ScreenRow(pane: .checks, text: "Problems to fix before trusting the figures", go: go)
                }
                Divider()
                Disclosure("Your data and backups") {
                    Bullet("Saved in \(model.dataDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).")
                    Bullet("Pick a cloud-synced folder in Settings (⌘,) to keep it safe across Macs.")
                    Bullet("A backup is made before every import or delete. Data → Restore from Backup… goes back to one. ⌘Z undoes changes, one at a time; ⇧⌘Z redoes.")
                    Bullet("Report losses on your CG1 even when no tax is due, so you can carry them forward.")
                }
                Divider()
                Disclosure("Keyboard shortcuts") {
                    Bullet("⌘Z undo · ⇧⌘Z redo · ⌘O import · ⌘E export · ⌘1–⌘6 switch screens · ⌘, settings · ⌘? this guide")
                    Bullet("⌘+ / ⌘− zoom in and out · ⌘0 default size · ⇧⌘R reload data")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    var rateText: String {
        model.data.settings.rates.sorted { $0.fromDay < $1.fromDay }.enumerated().map { i, r in
            i == 0 ? Fmt.pct(r.rate) : "\(Fmt.pct(r.rate)) from \(r.fromDay)"
        }.joined(separator: ", ")
    }
}

// MARK: - Components

private struct SectionTitle: View {
    let text: String, icon: String
    init(_ text: String, icon: String) { self.text = text; self.icon = icon }
    var body: some View { Label(text, systemImage: icon).appFont(.title2) }
}

private struct StatusCard<Actions: View>: View {
    let done: Bool, icon: String, title: String, subtitle: String
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon).font(.system(size: 22)).foregroundStyle(Color.accentColor)
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundStyle(done ? Color.positive : .secondary)
                    .accessibilityLabel(done ? "Done" : "To do")
            }
            Text(title).appFont(.statSmall).lineLimit(1).minimumScaleFactor(0.7)
            Text(subtitle).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack { actions() }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct StepCard: View {
    let n: Int, icon: String, title: String, text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(n)").appFont(.headline).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Color.accentColor, in: Circle())
                Spacer()
                Image(systemName: icon).font(.system(size: 22)).foregroundStyle(.secondary)
            }
            Text(title).appFont(.title3)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

private struct DateTile: View {
    let date: String, text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(date).appFont(.statSmall)
            Text(text).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

/// Expandable help row. Content lines up with the title text (not the chevron), and respects Reduce Motion.
private struct Disclosure<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                if reduceMotion { open.toggle() } else { withAnimation(.easeInOut(duration: 0.18)) { open.toggle() } }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .frame(width: 14)
                    Text(title).appFont(.headline)
                    Spacer()
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityHint(open ? "Collapse" : "Expand")

            if open {
                VStack(alignment: .leading, spacing: 10, content: content)
                    .padding(.leading, 24)
                    .padding(.bottom, 14)
            }
        }
    }
}

private struct ScreenRow: View {
    let pane: Pane, text: String, go: (Pane) -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: pane.icon).frame(width: 22).foregroundStyle(Color.accentColor)
            Button(pane.rawValue) { go(pane) }.buttonStyle(.link).fontWeight(.semibold)
            Text(text).foregroundStyle(.secondary)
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
