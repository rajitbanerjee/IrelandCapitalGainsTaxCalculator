import Foundation

public enum IrishDates {
    public static let dublin = TimeZone(identifier: "Europe/Dublin")!

    static let dublinCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = dublin; return c
    }()
    static let utcCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c
    }()

    /// Irish calendar day, "yyyy-MM-dd".
    public static func day(_ d: Date) -> String {
        let c = dublinCalendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public static func year(_ d: Date) -> Int { dublinCalendar.component(.year, from: d) }
    public static func month(_ d: Date) -> Int { dublinCalendar.component(.month, from: d) }

    /// Shifts a "yyyy-MM-dd" day string by `days`.
    public static func addDays(_ day: String, _ days: Int) -> String {
        guard let d = parseDay(day), let r = utcCalendar.date(byAdding: .day, value: days, to: d) else { return day }
        let c = utcCalendar.dateComponents([.year, .month, .day], from: r)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func parseDay(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return utcCalendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// Parses broker timestamps such as "2024-04-22 7:00:38", "2026-11-23 14:42:44+00:00",
    /// "2026-11-23T14:42:44.123Z" or "2024-04-22". Times without an offset are treated as UTC
    /// (Trading 212 exports in UTC).
    public static func parseTimestamp(_ raw: String) -> Date? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: "T", with: " ")
        var offsetSeconds = 0
        if s.hasSuffix("Z") { s.removeLast() }
        else if let r = s.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression),
                s.distance(from: s.startIndex, to: r.lowerBound) > 10 {
            let o = String(s[r]).replacingOccurrences(of: ":", with: "")
            let sign = o.hasPrefix("-") ? -1 : 1
            let digits = o.dropFirst()
            let h = Int(digits.prefix(2)) ?? 0, m = Int(digits.suffix(2)) ?? 0
            offsetSeconds = sign * (h * 3600 + m * 60)
            s = String(s[..<r.lowerBound])
        }
        let parts = s.split(separator: " ", omittingEmptySubsequences: true)
        guard let datePart = parts.first else { return nil }
        let dp = datePart.split(separator: "-").compactMap { Int($0) }
        guard dp.count == 3 else { return nil }
        var h = 0, mi = 0, sec = 0.0
        if parts.count > 1 {
            let tp = parts[1].split(separator: ":")
            guard tp.count >= 2 else { return nil }
            h = Int(tp[0]) ?? 0; mi = Int(tp[1]) ?? 0
            if tp.count > 2 { sec = Double(tp[2]) ?? 0 }
        }
        let whole = Int(sec)
        guard let base = utcCalendar.date(from: DateComponents(year: dp[0], month: dp[1], day: dp[2],
                                                               hour: h, minute: mi, second: whole)) else { return nil }
        return base.addingTimeInterval(sec - Double(whole) - Double(offsetSeconds))
    }

    public static let utc = TimeZone(identifier: "UTC")!

    /// Trade timestamps are shown in UTC, as in Trading 212 exports. Tax years and deadlines use Irish dates.
    public static func format(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_IE"); f.timeZone = utc
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: d)
    }
}
