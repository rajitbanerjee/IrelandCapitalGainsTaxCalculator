import SwiftUI
import CGTEngine

struct DashboardView: View {
    @State private var year: Int?
    var body: some View {
        ScrollView { DashboardContent(year: $year) }
    }
}

struct DashboardContent: View {
    @Environment(AppModel.self) private var model
    @Binding var year: Int?

    var body: some View {
        let years = model.report.years
        let selected = years.first { $0.year == (year ?? IrishDates.year(Date())) } ?? years.last
            VStack(alignment: .leading, spacing: 20) {
                if let y = selected {
                    HStack {
                        Text("Tax year").font(.title2)
                        Picker("", selection: Binding(get: { y.year }, set: { year = $0 })) {
                            ForEach(years.reversed()) { Text(String($0.year)).tag($0.year) }
                        }
                        .labelsHidden().frame(width: 100)
                        Spacer()
                        if y.incomplete {
                            Label("Incomplete: see Checks", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        }
                    }
                    YearCards(y: y)
                    HStack(alignment: .top, spacing: 20) {
                        Breakdown(y: y).frame(maxWidth: .infinity, alignment: .topLeading)
                        PaymentBox(y: y).frame(width: 340)
                    }
                }
                Text("All years").font(.title3).padding(.top, 8)
                AllYearsTable()
                    .frame(minHeight: CGFloat(80 + 28 * years.count))
                Text("Calculation aid only. Check unusual items with Revenue guidance or a tax adviser before filing.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
    }
}

struct YearCards: View {
    let y: YearSummary
    var body: some View {
        let c = y.computation
        HStack(spacing: 14) {
            Card(title: "CGT for \(String(y.year))", value: Fmt.eur(c.tax), tint: c.tax > 0.005 ? .orange : .green,
                 caption: c.net < 0 ? "Net loss, nothing due" : "Taxable \(Fmt.eur(c.taxable))")
            Card(title: "Pay by 15 Dec \(String(y.year))", value: Fmt.eur(y.dueBy15Dec), tint: .primary,
                 caption: "Disposals Jan–Nov")
            Card(title: "Pay by 31 Jan \(String(y.year + 1))", value: Fmt.eur(y.dueBy31Jan), tint: .primary,
                 caption: "Disposals in December")
            Card(title: "Losses carried forward", value: Fmt.eur(c.lossesCarriedForward), tint: .blue,
                 caption: "Report on return by 31 Oct \(String(y.year + 1))")
        }
    }
}

struct Card: View {
    let title: String, value: String, tint: Color, caption: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.system(size: 26, weight: .semibold, design: .rounded)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

struct Breakdown: View {
    let y: YearSummary
    var body: some View {
        let c = y.computation
        GroupBox("Calculation") {
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                line("Disposals (CGT)", "\(y.disposalCount)" + (y.excludedCount > 0 ? "  (+\(y.excludedCount) excluded)" : ""))
                line("Proceeds", Fmt.eur(y.proceeds))
                line("Gains", Fmt.eur(c.gains))
                line("Losses (this year)", Fmt.eur(-c.losses))
                Divider()
                line("Net gain / (loss)", Fmt.eur(c.net), bold: true)
                line("Losses brought forward", Fmt.eur(c.lossesBroughtForward))
                line("  used this year", Fmt.eur(-c.lossesBroughtForwardUsed))
                line("Annual exemption used", Fmt.eur(-c.exemptionUsed))
                Divider()
                line("Taxable gain", Fmt.eur(c.taxable), bold: true)
                ForEach(c.bands, id: \.rate) { b in
                    line("  at \(Fmt.pct(b.rate)) (gains \(Fmt.eur(b.gains)))", "\(Fmt.eur(b.taxable)) → \(Fmt.eur(b.tax))")
                }
                Divider()
                line("CGT", Fmt.eur(c.tax), bold: true)
            }
            .padding(6)
            if !y.notes.isEmpty {
                Text(y.notes.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).padding(.top, 4)
            }
        }
    }

    @ViewBuilder func line(_ k: String, _ v: String, bold: Bool = false) -> some View {
        GridRow {
            Text(k).fontWeight(bold ? .semibold : .regular)
            Text(v).fontWeight(bold ? .semibold : .regular).monospacedDigit().gridColumnAlignment(.trailing)
        }
    }
}

struct PaymentBox: View {
    @Environment(AppModel.self) private var model
    let y: YearSummary

    var body: some View {
        let p = model.payment(y.year)
        GroupBox("Payments & filing (your records)") {
            Form {
                TextField("CGT paid (€)", value: Binding(
                    get: { p.amountPaid },
                    set: { var q = model.payment(y.year); q.amountPaid = $0; model.setPayment(y.year, q) }),
                          format: .number.precision(.fractionLength(0...2)))
                TextField("Date paid", text: Binding(
                    get: { p.datePaid },
                    set: { var q = model.payment(y.year); q.datePaid = $0; model.setPayment(y.year, q) }),
                          prompt: Text("e.g. 2026-12-11"))
                TextField("Return filed", text: Binding(
                    get: { p.returnFiled },
                    set: { var q = model.payment(y.year); q.returnFiled = $0; model.setPayment(y.year, q) }),
                          prompt: Text("e.g. Form 11 on 2027-10-20"))
                LabeledContent("Balance") {
                    let bal = y.totalTax - (p.amountPaid ?? 0)
                    Text(Fmt.eur(bal)).monospacedDigit()
                        .foregroundStyle(bal > 0.5 ? .orange : .primary)
                }
            }
            .padding(6)
        }
    }
}

struct AllYearsTable: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Table(model.report.years.reversed()) {
            TableColumn("Year") { y in Text(String(y.year)) }.width(50)
            TableColumn("Net gain/(loss)") { y in Text(Fmt.eur(y.computation.net)).foregroundStyle(Color.gain(y.computation.net)).monospacedDigit() }
            TableColumn("Losses b/f") { y in Text(Fmt.eur(y.computation.lossesBroughtForward)).monospacedDigit() }
            TableColumn("Taxable") { y in Text(Fmt.eur(y.computation.taxable)).monospacedDigit() }
            TableColumn("CGT") { y in Text(Fmt.eur(y.totalTax)).monospacedDigit() }
            TableColumn("Paid") { y in Text(Fmt.eur(model.payment(y.year).amountPaid)).monospacedDigit() }
            TableColumn("Losses c/f") { y in Text(Fmt.eur(y.computation.lossesCarriedForward)).monospacedDigit() }
            TableColumn("Status") { y in
                let tags = Tags.year(y)
                Text(tags.isEmpty ? "OK" : tags.joined(separator: " · "))
                    .foregroundStyle(y.incomplete ? .red : .secondary)
                    .help(y.notes.isEmpty ? "No issues" : y.notes.joined(separator: "\n"))
            }
            .width(min: 140, ideal: 200)
        }
    }
}
