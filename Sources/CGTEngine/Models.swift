import Foundation

public enum TxKind: String, Codable, Sendable {
    case buy, sell, splitOpen, splitClose, other
}

/// One broker transaction relevant to CGT (buys, sells, splits, and unrecognised share events).
public struct Transaction: Codable, Identifiable, Hashable, Sendable {
    /// De-duplication key (broker ID + kind, or a composite key when the broker ID is missing).
    public var id: String
    /// Import order; tie-breaker for transactions with identical timestamps.
    public var seq: Int
    public var action: String
    public var kind: TxKind
    /// UTC instant of the transaction.
    public var time: Date
    public var isin: String
    public var ticker: String
    public var name: String
    public var brokerID: String
    public var shares: Double
    /// Trading 212 "Total": buys include all fees, sells are net of all fees.
    public var total: Double
    public var totalCurrency: String
    /// Optional EUR per 1 unit of `totalCurrency`. Overrides the ECB rate when set.
    public var fxToEUR: Double?
    public var source: String

    public init(id: String, seq: Int, action: String, kind: TxKind, time: Date, isin: String,
                ticker: String, name: String, brokerID: String, shares: Double, total: Double,
                totalCurrency: String, fxToEUR: Double?, source: String) {
        self.id = id; self.seq = seq; self.action = action; self.kind = kind; self.time = time
        self.isin = isin; self.ticker = ticker; self.name = name; self.brokerID = brokerID
        self.shares = shares; self.total = total; self.totalCurrency = totalCurrency
        self.fxToEUR = fxToEUR; self.source = source
    }
}

public enum TaxTreatment: String, Codable, CaseIterable, Sendable {
    case cgt = "CGT"
    case excluded = "Excluded"
}

public enum LossAllocation: String, Codable, CaseIterable, Sendable {
    /// Losses and exemption spread across rate bands in proportion to gains (conservative).
    case proRata
    /// Losses and exemption set against gains taxed at the highest rate first.
    case higherRateFirst

    public var label: String {
        switch self {
        case .proRata: return "Pro-rata across rates (conservative)"
        case .higherRateFirst: return "Higher-rate gains first"
        }
    }
}

public struct RateChange: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    /// First calendar day (Irish time) the rate applies, "yyyy-MM-dd".
    public var fromDay: String
    public var rate: Double
    public init(fromDay: String, rate: Double) { self.fromDay = fromDay; self.rate = rate }
}

public struct TaxSettings: Codable, Sendable {
    public var annualExemption: Double
    public var rates: [RateChange]
    public var lossAllocation: LossAllocation

    public init(annualExemption: Double, rates: [RateChange], lossAllocation: LossAllocation) {
        self.annualExemption = annualExemption; self.rates = rates; self.lossAllocation = lossAllocation
    }

    public static let irishDefault = TaxSettings(
        annualExemption: 1270,
        rates: [RateChange(fromDay: "1900-01-01", rate: 0.33),
                RateChange(fromDay: "2026-10-07", rate: 0.31)],
        lossAllocation: .proRata)

    public func rate(onDay day: String) -> Double {
        let sorted = rates.sorted { $0.fromDay < $1.fromDay }
        return sorted.last(where: { $0.fromDay <= day })?.rate ?? sorted.first?.rate ?? 0.33
    }
}

public struct Payment: Codable, Sendable, Hashable {
    public var amountPaid: Double?
    /// Surcharge, interest or penalties charged by Revenue for the year (adds to what's owed).
    public var surcharge: Double?
    public var datePaid: String
    public var returnFiled: String
    public init(amountPaid: Double? = nil, surcharge: Double? = nil, datePaid: String = "", returnFiled: String = "") {
        self.amountPaid = amountPaid; self.surcharge = surcharge; self.datePaid = datePaid; self.returnFiled = returnFiled
    }

    /// Tax + surcharge − paid.
    public func balance(tax: Double) -> Double { tax + (surcharge ?? 0) - (amountPaid ?? 0) }
}

/// Revenue expects CGT in whole euro, rounded up. Cents are settled first to avoid float noise (1063.0000001 → 1063).
public func roundUpToEuro(_ x: Double) -> Double {
    let cents = (x * 100).rounded()
    return max(0, (cents / 100).rounded(.up))
}

// MARK: - Report types

public struct Allocation: Sendable, Hashable {
    public var buyID: String
    public var buyTime: Date
    public var shares: Double
    public var unitCostEUR: Double?
    public var costEUR: Double?
    public var withinFourWeeksBefore: Bool
}

public struct Disposal: Identifiable, Sendable {
    public var id: String
    public var time: Date
    public var day: String
    public var taxYear: Int
    public var isin: String
    public var ticker: String
    public var name: String
    public var shares: Double
    public var proceedsEUR: Double?
    public var costEUR: Double?
    /// Proceeds minus matched cost, before any 4-week adjustments. Nil when data is missing.
    public var gain: Double?
    /// Loss on this sale ring-fenced because the same share was re-bought within 4 weeks.
    public var restrictedLoss: Double
    /// Earlier ring-fenced loss set against this sale's gain.
    public var restrictedLossUsed: Double
    /// Figure that counts towards the tax year. Nil when data is missing.
    public var allowable: Double?
    public var unmatchedShares: Double
    public var treatment: TaxTreatment
    public var rate: Double
    public var allocations: [Allocation]
    public var notes: [String]

    public var countsForCGT: Bool { treatment == .cgt }
}

public struct Lot: Identifiable, Sendable {
    public var id: String { buyID }
    public var buyID: String
    public var isin: String
    public var ticker: String
    public var name: String
    public var buyTime: Date
    public var originalShares: Double
    public var shares: Double
    public var unitCostEUR: Double?
    public var restrictedLossPerShare: Double
    public var costEUR: Double? { unitCostEUR.map { $0 * shares } }
}

public struct RateBand: Sendable, Hashable {
    public var rate: Double
    public var gains: Double
    public var taxable: Double
    public var tax: Double
}

public struct TaxComputation: Sendable {
    public var gains: Double = 0
    public var losses: Double = 0
    public var net: Double = 0
    public var lossesBroughtForward: Double = 0
    public var lossesBroughtForwardUsed: Double = 0
    public var exemptionUsed: Double = 0
    public var taxable: Double = 0
    public var lossesCarriedForward: Double = 0
    public var bands: [RateBand] = []
    public var tax: Double = 0
}

public struct YearSummary: Identifiable, Sendable {
    public var id: Int { year }
    public var year: Int
    public var proceeds: Double
    public var disposalCount: Int
    public var computation: TaxComputation
    /// Tax on Jan–Nov disposals (whole euro, rounded up), due 15 December of the tax year.
    public var dueBy15Dec: Double
    /// Extra tax from December disposals (whole euro), due 31 January of the following year.
    public var dueBy31Jan: Double
    public var incomplete: Bool
    public var excludedCount: Int
    public var notes: [String]

    /// CGT due for the year in whole euro, rounded up.
    public var totalTax: Double { roundUpToEuro(computation.tax) }
    /// Unrounded CGT.
    public var exactTax: Double { computation.tax }
}

public enum Severity: Int, Sendable, Comparable {
    case error = 0, warning = 1, info = 2
    public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
}

/// A one-click fix the UI can offer for a check.
public enum CheckAction: Sendable, Hashable {
    case addTransaction(isin: String, ticker: String)
    case fetchFX
    case exclude(isins: [String])
}

public struct Check: Identifiable, Sendable {
    public var id = UUID()
    public var severity: Severity
    public var title: String
    public var detail: String
    public var action: CheckAction?
    public init(_ severity: Severity, _ title: String, _ detail: String, action: CheckAction? = nil) {
        self.severity = severity; self.title = title; self.detail = detail; self.action = action
    }
}

public struct Report: Sendable {
    public var disposals: [Disposal]
    public var years: [YearSummary]
    public var holdings: [Lot]
    public var checks: [Check]
    public static let empty = Report(disposals: [], years: [], holdings: [], checks: [])
}
