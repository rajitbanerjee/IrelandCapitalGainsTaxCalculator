import Foundation

/// CSV exports (open directly in Excel / Numbers).
public enum Exporter {
    static func n(_ x: Double?, _ digits: Int = 2) -> String {
        guard let x else { return "" }
        return String(format: "%.\(digits)f", x)
    }

    public static func annual(_ r: Report, payments: [String: Payment]) -> String {
        let h = ["Tax year", "Disposals", "Proceeds EUR", "Gains EUR", "Losses EUR", "Net EUR",
                 "Losses b/f EUR", "Losses b/f used EUR", "Exemption used EUR", "Taxable EUR",
                 "Losses c/f EUR", "CGT exact EUR", "CGT due EUR (rounded up)", "Due by 15 Dec EUR", "Due by 31 Jan (next yr) EUR",
                 "Surcharge EUR", "Paid EUR", "Balance EUR", "Date paid", "CG1 filed", "Incomplete", "Notes"]
        let rows = r.years.map { y -> [String] in
            let c = y.computation
            let p = payments[String(y.year)]
            let paid = p?.amountPaid
            return [String(y.year), String(y.disposalCount), n(y.proceeds), n(c.gains), n(c.losses), n(c.net),
                    n(c.lossesBroughtForward), n(c.lossesBroughtForwardUsed), n(c.exemptionUsed), n(c.taxable),
                    n(c.lossesCarriedForward), n(c.tax), n(y.totalTax, 0), n(y.dueBy15Dec, 0), n(y.dueBy31Jan, 0),
                    n(p?.surcharge), n(paid), n((p ?? Payment()).balance(tax: y.totalTax)), p?.datePaid ?? "", p?.returnFiled ?? "",
                    y.incomplete ? "YES" : "", y.notes.joined(separator: "; ")]
        }
        return CSV.write(header: h, rows: rows)
    }

    public static func disposals(_ r: Report) -> String {
        let h = ["Date (UTC)", "Tax year", "Ticker", "ISIN", "Name", "Shares", "Proceeds EUR", "Cost EUR",
                 "Gain/(loss) EUR", "Loss ring-fenced EUR", "Ring-fenced loss used EUR", "Allowable EUR",
                 "Rate", "Treatment", "Unmatched shares", "Notes"]
        let rows = r.disposals.map { d in
            [IrishDates.format(d.time), String(d.taxYear), d.ticker, d.isin, d.name, n(d.shares, 8),
             n(d.proceedsEUR), n(d.costEUR), n(d.gain), n(d.restrictedLoss), n(d.restrictedLossUsed),
             n(d.allowable), n(d.rate * 100, 0) + "%", d.treatment.rawValue, n(d.unmatchedShares, 8),
             d.notes.joined(separator: "; ")]
        }
        return CSV.write(header: h, rows: rows)
    }

    public static func matching(_ r: Report) -> String {
        let h = ["Sale date (UTC)", "Ticker", "ISIN", "Buy date (UTC)", "Shares matched", "Unit cost EUR", "Cost EUR", "Bought within 4 weeks before"]
        var rows: [[String]] = []
        for d in r.disposals {
            for a in d.allocations {
                rows.append([IrishDates.format(d.time), d.ticker, d.isin, IrishDates.format(a.buyTime),
                             n(a.shares, 8), n(a.unitCostEUR, 6), n(a.costEUR), a.withinFourWeeksBefore ? "Yes" : ""])
            }
        }
        return CSV.write(header: h, rows: rows)
    }

    public static func holdings(_ r: Report) -> String {
        let h = ["Ticker", "ISIN", "Name", "Buy date (UTC)", "Shares remaining", "Unit cost EUR", "Cost EUR"]
        let rows = r.holdings.map { l in
            [l.ticker, l.isin, l.name, IrishDates.format(l.buyTime), n(l.shares, 8), n(l.unitCostEUR, 6), n(l.costEUR)]
        }
        return CSV.write(header: h, rows: rows)
    }

    /// Writes all exports into `folder`. Returns written file URLs.
    @discardableResult
    public static func writeAll(_ r: Report, payments: [String: Payment], to folder: URL) throws -> [URL] {
        let files: [(String, String)] = [
            ("Annual CGT.csv", annual(r, payments: payments)),
            ("Disposals.csv", disposals(r)),
            ("Matching Detail.csv", matching(r)),
            ("Holdings.csv", holdings(r)),
        ]
        return try files.map { name, body in
            let url = folder.appendingPathComponent(name)
            try body.write(to: url, atomically: true, encoding: .utf8)
            return url
        }
    }
}
