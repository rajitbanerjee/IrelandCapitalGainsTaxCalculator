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
                        Text("Tax year").appFont(.title2)
                        Picker("", selection: Binding(get: { y.year }, set: { year = $0 })) {
                            ForEach(years.reversed()) { Text(String($0.year)).tag($0.year) }
                        }
                        .labelsHidden().frame(width: 100)
                        Spacer()
                        if y.incomplete {
                            Label("Incomplete: see Checks", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.negative)
                        }
                    }
                    YearCards(y: y)
                    HStack(alignment: .top, spacing: 20) {
                        Breakdown(y: y).frame(maxWidth: .infinity, alignment: .topLeading)
                        PaymentBox(y: y).frame(width: 340)
                    }
                }
                Text("All years").appFont(.title3).padding(.top, 8)
                AllYearsTable()
                    .frame(minHeight: CGFloat(80 + 28 * years.count))
                Text("Calculation aid only. Check unusual items with Revenue guidance or a tax adviser before filing.")
                    .appFont(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
    }
}

struct YearCards: View {
    let y: YearSummary
    var body: some View {
        let c = y.computation
        HStack(spacing: 14) {
            Card(title: "CGT for \(String(y.year))", value: Fmt.whole(y.totalTax), tint: y.totalTax > 0 ? .caution : .positive,
                 caption: c.net < 0 ? "Net loss, nothing due"
                    : (y.totalTax > 0 ? "Rounded up from \(Fmt.eur(y.exactTax))" : "Taxable \(Fmt.eur(c.taxable))"))
            Card(title: "Pay by 15 Dec \(String(y.year))", value: Fmt.whole(y.dueBy15Dec), tint: .primary,
                 caption: "Disposals Jan–Nov")
            Card(title: "Pay by 31 Jan \(String(y.year + 1))", value: Fmt.whole(y.dueBy31Jan), tint: .primary,
                 caption: "Disposals in December")
            Card(title: "Losses carried forward", value: Fmt.eur(c.lossesCarriedForward), tint: .info,
                 caption: "Report on CG1 by 31 Oct \(String(y.year + 1))")
        }
    }
}

struct Card: View {
    let title: String, value: String, tint: Color, caption: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).appFont(.subheadline).foregroundStyle(.secondary)
            Text(value).appFont(.stat).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).appFont(.caption).foregroundStyle(.secondary)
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
                line("Losses brought forward used", Fmt.eur(-c.lossesBroughtForwardUsed))
                line("Annual exemption used", Fmt.eur(-c.exemptionUsed))
                Divider()
                line("Taxable gain", Fmt.eur(c.taxable), bold: true)
                ForEach(c.bands, id: \.rate) { b in
                    line("Taxed at \(Fmt.pct(b.rate)) (gains \(Fmt.eur(b.gains)))", "\(Fmt.eur(b.taxable)) → \(Fmt.eur(b.tax))")
                }
                Divider()
                line("CGT (exact)", Fmt.eur(c.tax))
                line("CGT due (rounded up to whole euro)", Fmt.whole(y.totalTax), bold: true)
            }
            .padding(6)
            if !y.notes.isEmpty {
                Text(y.notes.joined(separator: " · ")).appFont(.caption).foregroundStyle(.secondary).padding(.top, 4)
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
        let bal = p.balance(tax: y.totalTax)
        GroupBox("Payments & filing (your records)") {
            Form {
                TextField("CGT paid (€)", value: binding(\.amountPaid), format: .number.precision(.fractionLength(0...2)))
                DateField(label: "Date paid", value: binding(\.datePaid))
                TextField("Surcharge / interest (€)", value: binding(\.surcharge), format: .number.precision(.fractionLength(0...2)))
                    .help("Any late-filing surcharge or interest Revenue charged for this year")
                DateField(label: "CG1 filed", value: binding(\.returnFiled))
                LabeledContent("Balance") {
                    Text(bal > 0.004 ? "\(Fmt.eur(bal)) to pay" : (bal < -0.004 ? "\(Fmt.eur(-bal)) overpaid" : "Settled"))
                        .fontWeight(.semibold).monospacedDigit()
                        .foregroundStyle(bal > 0.004 ? Color.caution : Color.positive)
                }
            }
            .padding(6)
        }
    }

    func binding<T>(_ kp: WritableKeyPath<Payment, T>) -> Binding<T> {
        Binding(get: { model.payment(y.year)[keyPath: kp] },
                set: { var q = model.payment(y.year); q[keyPath: kp] = $0; model.setPayment(y.year, q) })
    }
}

/// Optional date stored as "yyyy-MM-dd": shows a date picker once set, with Set / Clear buttons.
struct DateField: View {
    let label: String
    @Binding var value: String

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 8) {
                if let d = DateField.parse(value) {
                    ISODatePicker(label: label, date: Binding(get: { d }, set: { value = DateField.format($0) }))
                    Button { value = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 22, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless).help("Clear")
                    .accessibilityLabel("Clear \(label.lowercased())")
                } else {
                    Button("Set Date…") { value = DateField.format(Date()) }
                }
            }
        }
    }

    static func parse(_ s: String) -> Date? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = IrishDates.dublin
        return f.date(from: String(s.prefix(10)))
    }
    static func format(_ d: Date) -> String { IrishDates.day(d) }
}

struct AllYearsTable: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Table(model.report.years.reversed()) {
            TableColumn("Year") { y in Text(String(y.year)) }.width(50)
            TableColumn("Net gain/(loss)") { y in Text(Fmt.eur(y.computation.net)).foregroundStyle(Color.gain(y.computation.net)).monospacedDigit() }
            TableColumn("Losses b/f") { y in Text(Fmt.eur(y.computation.lossesBroughtForward)).monospacedDigit() }
            TableColumn("Taxable") { y in Text(Fmt.eur(y.computation.taxable)).monospacedDigit() }
            TableColumn("CGT due") { y in Text(Fmt.whole(y.totalTax)).monospacedDigit().help("Exact: \(Fmt.eur(y.exactTax))") }
            TableColumn("Surcharge") { y in Text(Fmt.eur(model.payment(y.year).surcharge ?? 0)).monospacedDigit() }
            TableColumn("Paid") { y in Text(Fmt.eur(model.payment(y.year).amountPaid ?? 0)).monospacedDigit() }
            TableColumn("Balance") { y in
                let b = model.payment(y.year).balance(tax: y.totalTax)
                Text(abs(b) < 0.005 ? "Settled" : Fmt.eur(b)).monospacedDigit().foregroundStyle(b > 0.004 ? Color.caution : .secondary)
            }
            TableColumn("Losses c/f") { y in Text(Fmt.eur(y.computation.lossesCarriedForward)).monospacedDigit() }
            TableColumn("Status") { y in
                let tags = Tags.year(y)
                Text(tags.isEmpty ? "OK" : tags.joined(separator: " · "))
                    .foregroundStyle(y.incomplete ? Color.negative : .secondary)
                    .help(y.notes.isEmpty ? "No issues" : y.notes.joined(separator: "\n"))
            }
            .width(min: 140, ideal: 200)
        }
    }
}
