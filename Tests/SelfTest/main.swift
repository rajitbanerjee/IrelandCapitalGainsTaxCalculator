import Foundation
import CGTEngine

// Self-test runner (XCTest/swift-testing aren't available with Command Line Tools only).
// Usage: cgt-selftest [path/to/history-seed.csv]
var failures = 0
var passes = 0
func expect(_ cond: Bool, _ msg: String, file: String = #file, line: Int = #line) {
    if cond { passes += 1 } else { failures += 1; print("FAIL (line \(line)): \(msg)") }
}
func close(_ a: Double?, _ b: Double, _ tol: Double = 0.005) -> Bool { a.map { abs($0 - b) <= tol } ?? false }

let header = "Action,Time (UTC),ISIN,Ticker,Name,ID,No. of shares,Total,Currency (Total)"
func csv(_ lines: [String]) -> String { ([header] + lines).joined(separator: "\n") }
var idCounter = 0
func row(_ action: String, _ time: String, _ shares: Double, _ total: Double, isin: String = "US0000000001", ccy: String = "EUR") -> String {
    idCounter += 1
    return "\(action),\(time),\(isin),TEST,Test Co,EOF\(idCounter),\(shares),\(total),\(ccy)"
}
func run(_ lines: [String], settings: TaxSettings = .irishDefault, currentYear: Int = 2026) -> Report {
    var app = AppData()
    app.settings = settings
    app.merge(try! T212Importer.parse(text: csv(lines), source: "test", startSeq: 0))
    return CGTCalculator.compute(transactions: app.transactions, treatments: app.treatments,
                                 settings: settings, fx: app.fx, currentYear: currentYear)
}
func year(_ r: Report, _ y: Int) -> YearSummary { r.years.first { $0.year == y }! }

// 1. Timestamp parsing
do {
    let a = IrishDates.parseTimestamp("2024-04-22 7:00:38")!
    let b = IrishDates.parseTimestamp("2024-04-22 07:00:38+00:00")!
    let c = IrishDates.parseTimestamp("2024-04-22T08:00:38.000+01:00")!
    expect(a == b && b == c, "timestamp variants should be equal")
    expect(IrishDates.day(IrishDates.parseTimestamp("2026-12-31 23:30:00")!) == "2026-12-31", "Dublin day in winter")
    expect(IrishDates.day(IrishDates.parseTimestamp("2026-06-30 23:30:00")!) == "2026-07-01", "Dublin day in summer (IST)")
}

// 2. FIFO across lots (average cost would give a different answer)
do {
    let r = run([row("Market buy", "2025-01-02 10:00:00", 10, 1000),
                 row("Market buy", "2025-03-03 10:00:00", 10, 2000),
                 row("Market sell", "2025-06-02 10:00:00", 15, 4500)])
    expect(close(r.disposals[0].costEUR, 2000), "FIFO cost should be 2000, got \(String(describing: r.disposals[0].costEUR))")
    expect(close(r.disposals[0].gain, 2500), "FIFO gain 2500")
    expect(r.holdings.count == 1 && close(r.holdings[0].shares, 5) && close(r.holdings[0].costEUR, 1000), "5 shares @200 remain")
}

// 3. Shares bought in the 4 weeks before a sale are matched first
do {
    let r = run([row("Market buy", "2025-01-02 10:00:00", 10, 1000),
                 row("Market buy", "2025-05-20 10:00:00", 10, 2000),
                 row("Market sell", "2025-06-02 10:00:00", 10, 1500)])
    expect(close(r.disposals[0].costEUR, 2000), "4-week-before lot matched first")
    expect(close(r.disposals[0].allowable, -500), "loss -500")
}

// 4. Loss followed by re-purchase within 4 weeks is ring-fenced
do {
    let r = run([row("Market buy", "2025-01-02 10:00:00", 10, 2000),
                 row("Market sell", "2025-03-03 10:00:00", 10, 1000),
                 row("Market buy", "2025-03-17 10:00:00", 10, 1100),
                 row("Market sell", "2025-09-01 10:00:00", 10, 2500)])
    expect(close(r.disposals[0].gain, -1000) && close(r.disposals[0].allowable, 0), "loss fully ring-fenced")
    expect(close(r.disposals[1].gain, 1400) && close(r.disposals[1].allowable, 400), "ring-fenced loss used against re-bought shares")
    let y = year(r, 2025)
    expect(close(y.computation.losses, 0) && close(y.computation.gains, 400), "year totals reflect restriction")
}

// 5. Stock split keeps total cost
do {
    let r = run([row("Market buy", "2025-01-02 10:00:00", 2, 1000),
                 row("Stock split close", "2025-02-03 06:00:00", 2, 0),
                 row("Stock split open", "2025-02-03 06:00:00", 20, 0),
                 row("Market sell", "2025-06-02 10:00:00", 20, 1500)])
    expect(close(r.disposals[0].costEUR, 1000) && r.disposals[0].unmatchedShares == 0, "split cost preserved")
}

// 6. December gains are due 31 January
do {
    let r = run([row("Market buy", "2025-01-02 10:00:00", 20, 2000),
                 row("Market sell", "2025-11-10 10:00:00", 10, 6000),
                 row("Market sell", "2025-12-10 10:00:00", 10, 2000)])
    let y = year(r, 2025)
    expect(close(y.exactTax, (6000 - 1270) * 0.33), "full-year exact tax 1560.90")
    expect(y.totalTax == 1561, "rounded up to whole euro: \(y.totalTax)")
    expect(y.dueBy15Dec == 1231, "Jan–Nov portion rounded up (1230.90 → 1231): \(y.dueBy15Dec)")
    expect(y.dueBy31Jan == 330, "December portion = total − Jan–Nov: \(y.dueBy31Jan)")
}

// 7. Loss carry-forward over three years (losses used before the exemption)
do {
    let r = run([row("Market buy", "2024-01-02 10:00:00", 30, 9000),
                 row("Market sell", "2024-06-03 10:00:00", 10, 0),
                 row("Market sell", "2025-06-02 10:00:00", 10, 5000),
                 row("Market sell", "2026-03-02 10:00:00", 10, 6000)])
    expect(close(year(r, 2024).computation.lossesCarriedForward, 3000), "2024 c/f 3000")
    expect(close(year(r, 2025).computation.taxable, 0) && close(year(r, 2025).computation.lossesCarriedForward, 1000), "2025 uses 2000 b/f")
    expect(close(year(r, 2026).computation.taxable, 3000 - 1000 - 1270), "2026 taxable 730")
}

// 8. Two CGT rates in 2026 (33% to 6 Oct, 31% from 7 Oct)
do {
    let lines = [row("Market buy", "2026-01-05 10:00:00", 20, 2000),
                 row("Market sell", "2026-09-01 10:00:00", 10, 2000),
                 row("Market sell", "2026-11-02 10:00:00", 10, 2000)]
    var s = TaxSettings.irishDefault
    let pro = year(run(lines, settings: s), 2026)
    expect(close(pro.exactTax, 365 * 0.33 + 365 * 0.31), "pro-rata allocation: \(pro.exactTax)")
    s.lossAllocation = .higherRateFirst
    let hi = year(run(lines, settings: s), 2026)
    expect(close(hi.exactTax, 730 * 0.31), "higher-rate-first allocation: \(hi.exactTax)")
    expect(TaxSettings.irishDefault.rate(onDay: "2026-10-06") == 0.33 && TaxSettings.irishDefault.rate(onDay: "2026-10-07") == 0.31, "rate change date")
}

// 9. Re-importing the same export adds nothing; Total used as-is (no fee double count)
do {
    let text = "Action,Time,ISIN,Ticker,Name,ID,No. of shares,Price / share,Currency (Price / share),Total,Currency (Total),Ptm levy,Currency (Ptm levy),Currency conversion fee,Currency (Currency conversion fee)\n"
        + "Market buy,2026-01-02 10:00:00,GB0000000001,FCIT,F&C,EOF1,4000,3.10,GBP,12401.5,EUR,1.5,EUR,0.5,EUR\n"
        + "Market sell,2026-05-27 07:32:32,GB0000000001,FCIT,F&C,EOF2,4000,3.402,GBP,13606.5,EUR,1.5,EUR,,\n"
        + "Deposit,2026-01-01 09:00:00,,,,EOF3,,,,5000,EUR,,,,\n"
    var app = AppData()
    let r1 = try! T212Importer.parse(text: text, source: "a", startSeq: 0)
    let m1 = app.merge(r1)
    let m2 = app.merge(try! T212Importer.parse(text: text, source: "b", startSeq: 0))
    expect(m1.added == 2 && m2.added == 0 && m2.duplicates == 2 && r1.ignoredRows == 1, "dedupe + ignore deposits")
    let d = app.report().disposals[0]
    expect(close(d.proceedsEUR, 13606.5) && close(d.costEUR, 12401.5), "fees not double counted")
}

// 10a. Whole-euro rounding and payment balance
do {
    expect(roundUpToEuro(20.63) == 21 && roundUpToEuro(1062.6) == 1063, "round up to whole euro")
    expect(roundUpToEuro(1063.0000001) == 1063 && roundUpToEuro(0) == 0, "no rounding noise")
    let p = Payment(amountPaid: 22, surcharge: 1)
    expect(close(p.balance(tax: 21), 0), "tax 21 + surcharge 1 − paid 22 = settled")
}

// 10. Sale with no matching buys is flagged; excluded ISINs stay out of totals
do {
    let r = run([row("Market sell", "2026-02-02 10:00:00", 5, 500)])
    expect(r.disposals[0].unmatchedShares == 5 && r.checks.contains { $0.severity == .error }, "unmatched flagged")
    expect(year(r, 2026).incomplete, "year incomplete")
}

// 11. Sample fixture (fake data in Trading 212 export format)
do {
    let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    let url = here.appendingPathComponent("../Fixtures/sample-trading212.csv").standardized
    var app = AppData()
    let res = try! T212Importer.parse(text: try! String(contentsOf: url, encoding: .utf8), source: "fixture", startSeq: 0)
    app.merge(res)
    expect(res.ignoredRows == 2 && app.transactions.count == 6, "fixture: 6 trades, deposit + dividend ignored")
    let r = CGTCalculator.compute(transactions: app.transactions, treatments: [:], settings: .irishDefault, fx: app.fx, currentYear: 2026)
    expect(close(year(r, 2025).computation.net, 200) && close(year(r, 2025).totalTax, 0), "fixture 2025: net 200, no tax")
    expect(close(year(r, 2026).computation.taxable, 730) && year(r, 2026).dueBy15Dec == 241, "fixture 2026: €241 due 15 Dec (240.90 rounded up)")
}

// 11b. Storage: missing file, round trip through coordinated write/read, corrupt file is an error (never silently empty).
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cgt-selftest-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    setenv("CGT_DATA_DIR", dir.path, 1)
    if case .some(.none) = try? DataStore.peek(dir) { expect(true, "storage: no data file reads as nil") }
    else { expect(false, "storage: no data file reads as nil") }
    var app = AppData()
    app.merge(try! T212Importer.parse(text: header + "\nMarket buy,2026-01-05 09:00:00,IE0000000001,AAA,A plc,EOF1,10,1000,EUR", source: "t", startSeq: 0))
    try! DataStore.save(app)
    expect((try? DataStore.load())?.transactions.count == 1, "storage: save then load round-trips")
    DataStore.backup()
    try! Data("{}".utf8).write(to: DataStore.backups.appendingPathComponent("data-20200101-120000-manual.json"))
    let list = DataStore.listBackups()
    expect(list.count == 2 && list.first?.url.lastPathComponent.hasPrefix("data-2020") == false
           && (try? DataStore.read(file: list[0].url))??.transactions.count == 1,
           "backups: listed newest first, readable, extra name text after the timestamp is fine")
    try! Data("{ not json".utf8).write(to: DataStore.dataFile(in: dir))
    do { _ = try DataStore.peek(dir); expect(false, "storage: corrupt data file throws") }
    catch { expect(true, "storage: corrupt data file throws") }
    unsetenv("CGT_DATA_DIR")
}

// 11d. ECB rates are used as EUR per unit rounded to 4 dp, as on the ECB website (1 / 1.0939 USD = 0.9142).
do {
    var fx = FXCache()
    fx.merge("USD", ["2026-11-23": 1.0 / 1.0939])
    fx.merge("GBP", ["2026-11-23": 1.0 / 0.8574])
    let d = IrishDates.parseTimestamp("2026-11-23 14:43:36")!
    expect(fx.rate("USD", on: d) == 0.9142, "fx: USD rounded to 4 dp (0.9142)")
    expect(abs((fx.rate("GBX", on: d) ?? 0) - 0.011663) < 1e-12, "fx: GBX = rounded GBP rate / 100")
}

// 11e. ECB history file parsing (eurofxref-hist.xml format).
do {
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?><gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01" xmlns="http://www.ecb.int/vocabulary/2002-08-01/eurofxref"><Cube>\
    <Cube time="2026-11-23"><Cube currency="USD" rate="1.0939"/><Cube currency="JPY" rate="174.01"/><Cube currency="GBP" rate="0.8574"/></Cube>\
    <Cube time="2026-11-20"><Cube currency="USD" rate="1.099"/></Cube>\
    <Cube time="2020-01-02"><Cube currency="USD" rate="1.1193"/></Cube></Cube></gesmes:Envelope>
    """
    let r = ECB.parseHistory(Data(xml.utf8), currencies: ["USD", "GBP"], fromDay: "2026-01-01")
    expect(r["USD"]?.count == 2 && r["JPY"] == nil && r["USD"]?["2020-01-02"] == nil, "fx history: only requested currencies and dates")
    var fx = FXCache(); for (c, t) in r { fx.merge(c, t) }
    expect(fx.rate("USD", on: IrishDates.parseTimestamp("2026-11-23 14:43:36")!) == 0.9142, "fx history: USD 2026-11-23 = 0.9142")
}

// 11c. Trade times are shown in UTC (as in Trading 212 exports), even in Irish summer time.
expect(IrishDates.format(IrishDates.parseTimestamp("2026-07-01 07:00:38")!) == "2026-07-01 07:00", "dates: shown in UTC")

// 12. Your own data (optional): cgt-selftest path/to/history.csv
//     Reports the annual figures and fails if there are any error-level checks.
if CommandLine.arguments.count > 1 {
    let path = CommandLine.arguments[1]
    var app = AppData()
    app.merge(try! T212Importer.parse(text: try! String(contentsOfFile: path, encoding: .utf8), source: "history", startSeq: 0))
    var fx = app.fx
    _ = await ECB.fill(&fx, for: app.transactions)
    let r = CGTCalculator.compute(transactions: app.transactions, treatments: app.treatments,
                                  settings: .irishDefault, fx: fx)
    for y in r.years {
        print(String(format: "  %d: net %.2f, CGT %.2f, losses c/f %.2f", y.year, y.computation.net, y.totalTax, y.computation.lossesCarriedForward))
    }
    expect(!r.checks.contains { $0.severity == .error }, "no errors in history: \(r.checks.filter { $0.severity == .error }.map(\.title))")
}

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
