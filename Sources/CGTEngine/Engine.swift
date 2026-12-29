import Foundation

/// Irish CGT share-matching and annual computation.
///
/// Matching (per ISIN):
///  1. Shares acquired in the 4 weeks before a disposal are matched first (newest first).
///  2. Remaining shares are matched FIFO.
/// Loss restriction: if a disposal makes a loss and the same ISIN is re-acquired within 4 weeks after,
/// the loss on that many shares is ring-fenced: it can only reduce a later gain on the re-acquired shares.
public enum CGTCalculator {
    static let eps = 1e-6
    static let fourWeeks: TimeInterval = 28 * 86_400

    public static func eurAmount(_ t: Transaction, fx: FXCache) -> Double? {
        let ccy = t.totalCurrency.uppercased()
        if ccy == "EUR" { return t.total }
        if let r = t.fxToEUR { return t.total * r }
        if let r = fx.rate(ccy, on: t.time) { return t.total * r }
        return nil
    }

    final class LotState {
        var lot: Lot
        init(_ lot: Lot) { self.lot = lot }
    }

    public static func compute(transactions: [Transaction],
                               treatments: [String: TaxTreatment],
                               settings: TaxSettings,
                               fx: FXCache,
                               payments: [String: Payment] = [:],
                               currentYear: Int = IrishDates.year(Date())) -> Report {
        let txs = transactions.sorted { ($0.time, $0.seq) < ($1.time, $1.seq) }
        var checks: [Check] = []
        var lots: [String: [LotState]] = [:]
        var pendingRestricted: [String: Double] = [:] // buy tx id -> ring-fenced loss amount
        var disposals: [Disposal] = []

        // Pair split open/close rows by ISIN + timestamp.
        var splitPairs: [String: (close: Transaction?, open: Transaction?)] = [:]
        for t in txs where t.kind == .splitOpen || t.kind == .splitClose {
            let k = "\(t.isin)|\(Int(t.time.timeIntervalSince1970))"
            var p = splitPairs[k] ?? (nil, nil)
            if t.kind == .splitClose { p.close = t } else { p.open = t }
            splitPairs[k] = p
        }
        for (_, p) in splitPairs where p.close == nil || p.open == nil {
            let t = (p.close ?? p.open)!
            checks.append(Check(.error, "Unpaired stock split",
                                "\(t.ticker) (\(t.isin)) on \(IrishDates.format(t.time)): only the '\(t.action)' row was found. Holdings after this date may be wrong."))
        }

        var missingFX: [String] = []

        for (i, t) in txs.enumerated() {
            switch t.kind {
            case .buy:
                guard t.shares > eps else {
                    checks.append(Check(.warning, "Buy with zero shares", "\(t.ticker) on \(IrishDates.format(t.time)) ignored."))
                    continue
                }
                let eur = eurAmount(t, fx: fx)
                if eur == nil { missingFX.append("\(t.ticker) buy \(IrishDates.day(t.time)) (\(t.totalCurrency))") }
                let restricted = pendingRestricted[t.id] ?? 0
                let lot = Lot(buyID: t.id, isin: t.isin, ticker: t.ticker, name: t.name, buyTime: t.time,
                              originalShares: t.shares, shares: t.shares,
                              unitCostEUR: eur.map { $0 / t.shares },
                              restrictedLossPerShare: restricted / t.shares)
                lots[t.isin, default: []].append(LotState(lot))

            case .splitClose:
                let k = "\(t.isin)|\(Int(t.time.timeIntervalSince1970))"
                guard let open = splitPairs[k]?.open, t.shares > eps else { continue }
                let ratio = open.shares / t.shares
                for s in lots[t.isin] ?? [] {
                    s.lot.shares *= ratio
                    s.lot.originalShares *= ratio
                    if let u = s.lot.unitCostEUR { s.lot.unitCostEUR = u / ratio }
                    s.lot.restrictedLossPerShare /= ratio
                }
                let held = (lots[t.isin] ?? []).reduce(0) { $0 + $1.lot.shares }
                if abs(held - open.shares) > 1e-4 {
                    checks.append(Check(.warning, "Split share count mismatch",
                                        "\(t.ticker) split on \(IrishDates.day(t.time)): holdings after split \(fmt(held)) vs broker \(fmt(open.shares))."))
                }

            case .splitOpen:
                continue

            case .other:
                checks.append(Check(.warning, "Unrecognised share event",
                                    "\(t.action): \(t.ticker) (\(t.isin)) on \(IrishDates.format(t.time)). Not included in calculations; review manually (e.g. spin-off, merger, transfer)."))

            case .sell:
                let treatment = treatments[t.isin] ?? .cgt
                let day = IrishDates.day(t.time)
                var notes: [String] = []
                let proceeds = eurAmount(t, fx: fx)
                if proceeds == nil {
                    missingFX.append("\(t.ticker) sell \(day) (\(t.totalCurrency))")
                    notes.append("Missing FX rate")
                }

                // Match lots: 4-week-before acquisitions newest first, then FIFO.
                let cutoff = t.time.addingTimeInterval(-fourWeeks)
                let available = (lots[t.isin] ?? []).filter { $0.lot.shares > eps }
                let recent = available.filter { $0.lot.buyTime >= cutoff }.reversed()
                let older = available.filter { $0.lot.buyTime < cutoff }
                var remaining = t.shares
                var cost: Double? = 0
                var restrictedUsable = 0.0
                var allocs: [Allocation] = []
                for s in Array(recent) + older {
                    if remaining <= eps { break }
                    let take = min(remaining, s.lot.shares)
                    let c = s.lot.unitCostEUR.map { $0 * take }
                    if let c, let cc = cost { cost = cc + c } else { cost = nil }
                    restrictedUsable += s.lot.restrictedLossPerShare * take
                    allocs.append(Allocation(buyID: s.lot.buyID, buyTime: s.lot.buyTime, shares: take,
                                             unitCostEUR: s.lot.unitCostEUR, costEUR: c,
                                             withinFourWeeksBefore: s.lot.buyTime >= cutoff))
                    s.lot.shares -= take
                    remaining -= take
                }
                if allocs.contains(where: { $0.withinFourWeeksBefore }) {
                    notes.append("Matched with shares bought in the 4 weeks before")
                }
                if cost == nil { notes.append("Missing FX on a matched buy") }

                let unmatched = remaining > eps ? remaining : 0
                if unmatched > 0 {
                    notes.append("\(fmt(unmatched)) shares have no matching buy")
                    checks.append(Check(.error, "Sale without matching buys",
                                        "\(t.ticker) (\(t.isin)) sold \(fmt(t.shares)) on \(day) but only \(fmt(t.shares - unmatched)) were held. Import older exports, or add the missing purchase (e.g. transfer in, other broker).",
                                        action: .addTransaction(isin: t.isin, ticker: t.ticker)))
                }

                var gain: Double? = nil
                if let p = proceeds, let c = cost, unmatched == 0 { gain = p - c }

                var restrictedLoss = 0.0
                var restrictedUsed = 0.0
                var allowable = gain
                if treatment == .cgt, let g = gain {
                    if g > 0 && restrictedUsable > 0 {
                        restrictedUsed = min(restrictedUsable, g)
                        allowable = g - restrictedUsed
                        notes.append("Ring-fenced earlier loss of €\(money(restrictedUsed)) used")
                    } else if g < 0 && restrictedUsable > 0 {
                        notes.append("Ring-fenced earlier loss of €\(money(restrictedUsable)) cannot be used (this sale is also a loss)")
                    }
                    if g < -eps {
                        // Re-acquisitions of the same ISIN within 4 weeks after this loss-making sale.
                        let limit = t.time.addingTimeInterval(fourWeeks)
                        var left = t.shares
                        let lossPerShare = -g / t.shares
                        for f in txs[(i + 1)...] {
                            if f.time > limit { break }
                            guard f.kind == .buy, f.isin == t.isin, left > eps else { continue }
                            let take = min(left, f.shares)
                            pendingRestricted[f.id, default: 0] += lossPerShare * take
                            restrictedLoss += lossPerShare * take
                            left -= take
                        }
                        if restrictedLoss > eps {
                            allowable = g + restrictedLoss
                            notes.append("4-week rule: €\(money(restrictedLoss)) of loss ring-fenced (same share re-bought within 4 weeks)")
                            checks.append(Check(.warning, "4-week loss restriction applied",
                                                "\(t.ticker) sold at a loss on \(day) and re-bought within 4 weeks. €\(money(restrictedLoss)) of loss only usable against a later gain on the re-bought shares."))
                        }
                    }
                }
                if treatment == .excluded { notes.append("Excluded from CGT") }

                disposals.append(Disposal(
                    id: t.id, time: t.time, day: day, taxYear: IrishDates.year(t.time), isin: t.isin,
                    ticker: t.ticker, name: t.name, shares: t.shares, proceedsEUR: proceeds, costEUR: cost,
                    gain: gain, restrictedLoss: restrictedLoss, restrictedLossUsed: restrictedUsed,
                    allowable: allowable, unmatchedShares: unmatched, treatment: treatment,
                    rate: settings.rate(onDay: day), allocations: allocs, notes: notes))
            }
        }

        if !missingFX.isEmpty {
            checks.append(Check(.error, "Missing FX rates (\(missingFX.count))",
                                missingFX.prefix(20).joined(separator: "; ") + (missingFX.count > 20 ? "; …" : "")
                                + ". Fetch ECB rates, or set a rate on the transaction (right-click in Transactions).",
                                action: .fetchFX))
        }

        // Fund-like ISINs (IE/LU domiciled) still treated as CGT.
        let fundTxs = txs.filter { ($0.isin.hasPrefix("IE") || $0.isin.hasPrefix("LU")) && (treatments[$0.isin] == nil) }
        let fundLike = Set(fundTxs.map { "\($0.ticker) (\($0.isin))" })
        if !fundLike.isEmpty {
            checks.append(Check(.warning, "Irish/Luxembourg ISINs treated as CGT",
                                fundLike.sorted().joined(separator: ", ") + ". If any is an ETF/fund it falls under exit tax, not CGT, so set it to Excluded. Irish companies (e.g. Ryanair) stay CGT.",
                                action: .exclude(isins: Array(Set(fundTxs.map(\.isin))).sorted())))
        }

        let years = summarise(disposals: disposals, settings: settings, currentYear: currentYear)
        for y in years where y.incomplete {
            checks.append(Check(.error, "\(y.year) figures incomplete",
                                "At least one \(y.year) disposal has missing FX or unmatched shares. Totals for \(y.year) are not reliable."))
        }

        let holdings = lots.values.flatMap { $0 }.map(\.lot).filter { $0.shares > eps }
            .sorted { ($0.ticker, $0.buyTime) < ($1.ticker, $1.buyTime) }

        checks.sort { $0.severity < $1.severity }
        if checks.isEmpty { checks.append(Check(.info, "All checks passed", "No issues found.")) }
        return Report(disposals: disposals, years: years, holdings: holdings, checks: checks)
    }

    // MARK: - Annual computation

    public static func summarise(disposals: [Disposal], settings: TaxSettings, currentYear: Int) -> [YearSummary] {
        let cgt = disposals.filter(\.countsForCGT)
        guard let first = disposals.map(\.taxYear).min() else { return [] }
        let last = max(disposals.map(\.taxYear).max() ?? first, currentYear)
        var lossBF = 0.0
        var out: [YearSummary] = []
        for year in first...last {
            let ds = cgt.filter { $0.taxYear == year }
            let excluded = disposals.filter { $0.taxYear == year && !$0.countsForCGT }.count
            let valid = ds.filter { $0.allowable != nil }
            let full = tax(valid, lossesBroughtForward: lossBF, settings: settings)
            let initial = tax(valid.filter { IrishDates.month($0.time) <= 11 }, lossesBroughtForward: lossBF, settings: settings)
            var notes: [String] = []
            if valid.contains(where: { $0.restrictedLoss > 0 }) { notes.append("4-week loss restriction applied") }
            if excluded > 0 { notes.append("\(excluded) excluded disposal(s)") }
            out.append(YearSummary(
                year: year,
                proceeds: valid.reduce(0) { $0 + ($1.proceedsEUR ?? 0) },
                disposalCount: ds.count,
                computation: full,
                dueBy15Dec: min(roundUpToEuro(initial.tax), roundUpToEuro(full.tax)),
                dueBy31Jan: roundUpToEuro(full.tax) - min(roundUpToEuro(initial.tax), roundUpToEuro(full.tax)),
                incomplete: valid.count != ds.count,
                excludedCount: excluded,
                notes: notes))
            lossBF = full.lossesCarriedForward
        }
        return out
    }

    /// Order of set-off: current-year losses, then losses brought forward, then the annual exemption.
    public static func tax(_ ds: [Disposal], lossesBroughtForward bf: Double, settings: TaxSettings) -> TaxComputation {
        var c = TaxComputation()
        c.lossesBroughtForward = bf
        var gainsByRate: [Double: Double] = [:]
        for d in ds {
            guard let a = d.allowable else { continue }
            if a > 0 { gainsByRate[d.rate, default: 0] += a; c.gains += a }
            else { c.losses += -a }
        }
        c.net = c.gains - c.losses
        guard c.net > 0 else {
            c.lossesCarriedForward = bf - c.net
            c.bands = gainsByRate.map { RateBand(rate: $0.key, gains: $0.value, taxable: 0, tax: 0) }
                .sorted { $0.rate > $1.rate }
            return c
        }
        c.lossesBroughtForwardUsed = min(bf, c.net)
        let afterBF = c.net - c.lossesBroughtForwardUsed
        c.exemptionUsed = min(settings.annualExemption, afterBF)
        c.taxable = afterBF - c.exemptionUsed
        c.lossesCarriedForward = bf - c.lossesBroughtForwardUsed

        var bands = gainsByRate.map { RateBand(rate: $0.key, gains: $0.value, taxable: 0, tax: 0) }
            .sorted { $0.rate > $1.rate }
        switch settings.lossAllocation {
        case .proRata:
            for i in bands.indices { bands[i].taxable = bands[i].gains / c.gains * c.taxable }
        case .higherRateFirst:
            var deductions = c.gains - c.taxable
            for i in bands.indices {
                let d = min(deductions, bands[i].gains)
                bands[i].taxable = bands[i].gains - d
                deductions -= d
            }
        }
        for i in bands.indices { bands[i].tax = bands[i].taxable * bands[i].rate }
        c.bands = bands
        c.tax = bands.reduce(0) { $0 + $1.tax }
        return c
    }

    static func fmt(_ x: Double) -> String { String(format: "%.6g", x) }
    static func money(_ x: Double) -> String { String(format: "%.2f", x) }
}
