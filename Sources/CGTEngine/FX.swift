import Foundation

/// Cached ECB reference rates, stored as EUR per 1 unit of foreign currency.
public struct FXCache: Codable, Sendable {
    /// currency -> "yyyy-MM-dd" -> EUR per unit
    public var rates: [String: [String: Double]] = [:]

    public init() {}

    /// Rate for the Irish calendar day of `date`, falling back up to 7 days for weekends/holidays.
    /// EUR per unit, rounded to 4 decimal places to match the ECB website (e.g. 1 / 1.0939 USD = 0.9142).
    public func rate(_ currency: String, on date: Date) -> Double? {
        var ccy = currency.uppercased()
        var factor = 1.0
        if ccy == "EUR" { return 1 }
        if ccy == "GBX" || ccy == "GBP." { ccy = "GBP"; factor = 0.01 }
        guard let table = rates[ccy] else { return nil }
        var day = IrishDates.day(date)
        for _ in 0...7 {
            if let r = table[day] { return (r * 10_000).rounded() / 10_000 * factor }
            day = IrishDates.addDays(day, -1)
        }
        return nil
    }

    public mutating func merge(_ currency: String, _ table: [String: Double]) {
        rates[currency, default: [:]].merge(table) { _, new in new }
    }
}

public enum ECB {
    /// Fetches daily reference rates from the ECB Data Portal. Returns EUR per 1 unit of `currency`.
    public static func fetch(currency: String, fromDay: String, toDay: String) async throws -> [String: Double] {
        let ccy = currency.uppercased()
        guard ccy.count == 3, ccy.allSatisfy({ $0.isASCII && $0.isLetter }) else { return [:] }
        var comps = URLComponents(string: "https://data-api.ecb.europa.eu/service/data/EXR/D.\(ccy).EUR.SP00.A")!
        comps.queryItems = [
            URLQueryItem(name: "format", value: "csvdata"),
            URLQueryItem(name: "startPeriod", value: fromDay),
            URLQueryItem(name: "endPeriod", value: toDay),
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode == 404 { return [:] } // no data in range
        guard let h = resp as? HTTPURLResponse, (200..<300).contains(h.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let rows = CSV.parse(String(decoding: data, as: UTF8.self))
        guard let header = rows.first,
              let iDay = header.firstIndex(of: "TIME_PERIOD"),
              let iVal = header.firstIndex(of: "OBS_VALUE") else { return [:] }
        var out: [String: Double] = [:]
        for r in rows.dropFirst() where r.count > max(iDay, iVal) {
            if let v = Double(r[iVal]), v > 0 { out[r[iDay]] = 1.0 / v }
        }
        return out
    }

    /// Currencies and day ranges that still need rates for the given transactions.
    public static func missing(for txs: [Transaction], cache: FXCache) -> [String: (String, String)] {
        var need: [String: (String, String)] = [:]
        for t in txs where t.kind == .buy || t.kind == .sell {
            if t.fxToEUR != nil || t.totalCurrency == "EUR" { continue }
            if cache.rate(t.totalCurrency, on: t.time) != nil { continue }
            var ccy = t.totalCurrency
            if ccy == "GBX" { ccy = "GBP" }
            let day = IrishDates.day(t.time)
            if let cur = need[ccy] {
                need[ccy] = (min(cur.0, IrishDates.addDays(day, -10)), max(cur.1, day))
            } else {
                need[ccy] = (IrishDates.addDays(day, -10), day)
            }
        }
        return need
    }

    /// Fills `cache` with any rates needed by `txs`. Returns a list of errors (empty on success).
    public static func fill(_ cache: inout FXCache, for txs: [Transaction]) async -> [String] {
        var errors: [String] = []
        for (ccy, range) in missing(for: txs, cache: cache).sorted(by: { $0.key < $1.key }) {
            do {
                let table = try await fetch(currency: ccy, fromDay: range.0, toDay: range.1)
                cache.merge(ccy, table)
            } catch {
                errors.append("Could not fetch ECB \(ccy) rates (\(range.0)…\(range.1)): \(error.localizedDescription)")
            }
        }
        return errors
    }
}
