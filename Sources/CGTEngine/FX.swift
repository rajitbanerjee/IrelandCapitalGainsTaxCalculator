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
            URLQueryItem(name: "detail", value: "dataonly"),
            URLQueryItem(name: "startPeriod", value: fromDay),
            URLQueryItem(name: "endPeriod", value: toDay),
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 60 // the Data API can take 20-30 s for a query it hasn't cached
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
            // Trades with your own rate are included too, so switching one to the ECB rate is instant.
            if t.totalCurrency == "EUR" { continue }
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
    /// The ECB's full daily reference-rate history (all currencies since 1999) as one static file.
    /// Much faster than the Data API, which can take 20-30 s per uncached query.
    static let historyURL = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-hist.xml")!

    /// Fetches the history file and returns EUR per unit for `currencies`, from `fromDay` onwards.
    public static func fetchHistory(currencies: Set<String>, fromDay: String) async throws -> [String: [String: Double]] {
        var req = URLRequest(url: historyURL)
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let h = resp as? HTTPURLResponse, (200..<300).contains(h.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return parseHistory(data, currencies: currencies, fromDay: fromDay)
    }

    /// Parses eurofxref-hist.xml: <Cube time="yyyy-MM-dd"><Cube currency="USD" rate="1.0939"/>…</Cube>.
    public static func parseHistory(_ data: Data, currencies: Set<String>, fromDay: String) -> [String: [String: Double]] {
        final class Delegate: NSObject, XMLParserDelegate {
            let currencies: Set<String>, fromDay: String
            var day: String?
            var out: [String: [String: Double]] = [:]
            init(_ c: Set<String>, _ f: String) { currencies = c; fromDay = f }
            func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                        attributes a: [String: String] = [:]) {
                guard name == "Cube" else { return }
                if let t = a["time"] { day = t >= fromDay ? t : nil; return }
                if let d = day, let c = a["currency"], currencies.contains(c), let v = a["rate"].flatMap(Double.init), v > 0 {
                    out[c, default: [:]][d] = 1.0 / v
                }
            }
        }
        let delegate = Delegate(currencies, fromDay)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.out
    }

    /// Fills `cache` with every rate the transactions need: first from the history file,
    /// then from the Data API for anything still missing. Returns error messages, if any.
    public static func fill(_ cache: inout FXCache, for txs: [Transaction]) async -> [String] {
        let need = missing(for: txs, cache: cache)
        guard !need.isEmpty else { return [] }
        var errors: [String] = []
        do {
            let from = need.values.map(\.0).min()!
            for (ccy, table) in try await fetchHistory(currencies: Set(need.keys), fromDay: from) {
                cache.merge(ccy, table)
            }
        } catch {
            errors.append("ECB history file: \(error.localizedDescription)")
        }
        let still = missing(for: txs, cache: cache)
        guard !still.isEmpty else { return [] }
        for (ccy, range) in still.sorted(by: { $0.key < $1.key }) {
            do {
                let table = try await fetch(currency: ccy, fromDay: range.0, toDay: range.1)
                cache.merge(ccy, table)
            } catch {
                errors.append("Could not fetch ECB \(ccy) rates (\(range.0)…\(range.1)): \(error.localizedDescription)")
            }
        }
        // Only report errors for rates that are still needed by trades without their own rate.
        let needed = missing(for: txs.filter { $0.fxToEUR == nil }, cache: cache)
        return needed.isEmpty ? [] : errors
    }
}
