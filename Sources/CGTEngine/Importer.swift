import Foundation

public struct ImportResult: Sendable {
    public var transactions: [Transaction] = []
    /// Per-ISIN treatments found in an optional "Tax Treatment" column.
    public var treatments: [String: TaxTreatment] = [:]
    public var ignoredRows = 0
    public var warnings: [String] = []
}

public enum ImportError: Error, LocalizedError {
    case missingColumns([String])
    case empty

    public var errorDescription: String? {
        switch self {
        case .missingColumns(let c): return "CSV is missing required column(s): \(c.joined(separator: ", "))"
        case .empty: return "CSV is empty"
        }
    }
}

/// Reads Trading 212 CSV exports (columns matched by header name, so extra/reordered columns are fine).
/// Also accepts the optional columns "FX Rate to EUR" and "Tax Treatment" used by the history seed file.
public enum T212Importer {
    public static func classify(_ action: String) -> TxKind {
        let a = action.trimmingCharacters(in: .whitespaces).lowercased()
        if a == "stock split open" { return .splitOpen }
        if a == "stock split close" { return .splitClose }
        if a == "buy" || a.hasSuffix(" buy") { return .buy }
        if a == "sell" || a.hasSuffix(" sell") { return .sell }
        return .other
    }

    /// Actions that carry an ISIN but are not CGT share events.
    static func isIgnorableOther(_ action: String) -> Bool {
        let a = action.lowercased()
        return a.contains("dividend") || a.contains("interest") || a.contains("deposit")
            || a.contains("withdrawal") || a.contains("currency conversion") || a.contains("lending")
            || a.contains("cashback") || a.contains("card")
    }

    public static func parse(text: String, source: String, startSeq: Int) throws -> ImportResult {
        let rows = CSV.parse(text)
        guard let header = rows.first else { throw ImportError.empty }
        var col: [String: Int] = [:]
        for (i, h) in header.enumerated() {
            let k = h.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if col[k] == nil { col[k] = i }
        }
        func idx(_ names: String...) -> Int? { names.lazy.compactMap { col[$0.lowercased()] }.first }

        let iAction = idx("Action"), iTime = idx("Time (UTC)", "Time", "Date", "Date (UTC)")
        var missing: [String] = []
        if iAction == nil { missing.append("Action") }
        if iTime == nil { missing.append("Time") }
        let iTotal = idx("Total"), iTotalCcy = idx("Currency (Total)")
        let iTotalEUR = idx("Total (EUR)")
        if iTotal == nil && iTotalEUR == nil { missing.append("Total") }
        guard missing.isEmpty else { throw ImportError.missingColumns(missing) }

        let iISIN = idx("ISIN"), iTicker = idx("Ticker"), iName = idx("Name"), iID = idx("ID")
        let iShares = idx("No. of shares"), iFX = idx("FX Rate to EUR"), iTreat = idx("Tax Treatment")

        var result = ImportResult()
        var seq = startSeq
        for (rowNo, r) in rows.dropFirst().enumerated() {
            func v(_ i: Int?) -> String {
                guard let i, i < r.count else { return "" }
                return r[i].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            func num(_ i: Int?) -> Double? {
                let s = v(i).replacingOccurrences(of: ",", with: "")
                return s.isEmpty ? nil : Double(s)
            }
            let action = v(iAction)
            if action.isEmpty { continue }
            let kind = classify(action)
            let isin = v(iISIN).uppercased()
            if kind == .other && (isin.isEmpty || isIgnorableOther(action)) { result.ignoredRows += 1; continue }

            let timeRaw = v(iTime)
            guard let time = IrishDates.parseTimestamp(timeRaw) else {
                result.warnings.append("\(source) row \(rowNo + 2): unreadable time '\(timeRaw)', skipped")
                continue
            }
            if isin.isEmpty {
                result.warnings.append("\(source) row \(rowNo + 2): \(action) has no ISIN, skipped")
                continue
            }
            var total: Double
            var ccy: String
            if let t = num(iTotal) {
                total = abs(t)
                ccy = v(iTotalCcy).uppercased()
                if ccy.isEmpty { ccy = iTotalEUR != nil ? "EUR" : "" }
            } else if let t = num(iTotalEUR) {
                total = abs(t); ccy = "EUR"
            } else { total = 0; ccy = "EUR" }
            if ccy.isEmpty {
                result.warnings.append("\(source) row \(rowNo + 2): no currency for Total, assumed EUR")
                ccy = "EUR"
            }
            var fx = num(iFX)
            if let f = fx, f <= 0 { fx = nil }
            if ccy == "EUR" { fx = nil }

            let brokerID = v(iID)
            let shares = abs(num(iShares) ?? 0)
            let genericIDs: Set<String> = ["", "REVOLUT", "N/A", "NA", "-"]
            let key: String
            if !genericIDs.contains(brokerID.uppercased()) {
                key = "\(brokerID)|\(kind.rawValue)"
            } else {
                key = "\(action)|\(Int(time.timeIntervalSince1970))|\(isin)|\(String(format: "%.8f", shares))|\(String(format: "%.4f", total))|\(brokerID)"
            }

            let treat = v(iTreat).lowercased()
            if !treat.isEmpty {
                let excluded = treat.hasPrefix("review") || treat.hasPrefix("excluded") || treat.hasPrefix("exit")
                    || treat.hasPrefix("non-cgt") || treat.hasPrefix("outside")
                if excluded { result.treatments[isin] = .excluded }
            }

            result.transactions.append(Transaction(
                id: key, seq: seq, action: action, kind: kind, time: time, isin: isin,
                ticker: v(iTicker), name: v(iName), brokerID: brokerID, shares: shares,
                total: total, totalCurrency: ccy, fxToEUR: fx, source: source))
            seq += 1
        }
        return result
    }
}
