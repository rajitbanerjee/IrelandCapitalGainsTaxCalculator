import Foundation
import CGTEngine

// Command-line report: ie-cgt [--no-fetch] [--save] [--export DIR] [file1.csv ...]
//   --save   merge the files into the app's data store (same data the macOS app uses) and report on all of it
var args = Array(CommandLine.arguments.dropFirst())
let noFetch = args.contains("--no-fetch")
let useStore = args.contains("--save")
args.removeAll { $0 == "--no-fetch" || $0 == "--save" }
var exportDir: String? = nil
if let i = args.firstIndex(of: "--export"), i + 1 < args.count {
    exportDir = args[i + 1]; args.removeSubrange(i...(i + 1))
}
guard !args.isEmpty || useStore else {
    print("usage: ie-cgt [--no-fetch] [--save] [--export DIR] <trading212.csv> [...]")
    exit(2)
}

var app = AppData()
if useStore {
    do { app = try DataStore.load() } catch { print("Cannot read \(DataStore.file.path): \(error)"); exit(1) }
    DataStore.backup()
}
for path in args {
    do {
        let text = try String(contentsOfFile: path, encoding: .utf8)
        let res = try T212Importer.parse(text: text, source: (path as NSString).lastPathComponent, startSeq: app.nextSeq)
        let m = app.merge(res)
        print("Imported \(path): \(m.added) new, \(m.duplicates) duplicate, \(res.ignoredRows) non-share rows ignored")
        res.warnings.forEach { print("  ! \($0)") }
    } catch {
        print("Failed to import \(path): \(error.localizedDescription)"); exit(1)
    }
}

if !noFetch {
    var fx = app.fx
    let errs = await ECB.fill(&fx, for: app.transactions)
    errs.forEach { print("  ! \($0)") }
    app.fx = fx
}

if useStore {
    do { try DataStore.save(app); print("Saved to \(DataStore.file.path)") } catch { print("Save failed: \(error)"); exit(1) }
}

let r = app.report()
func m(_ x: Double?) -> String { x.map { String(format: "%12.2f", $0) } ?? "         n/a" }

print("\nDISPOSALS")
for d in r.disposals {
    print("\(d.day)  \(d.ticker.padding(toLength: 7, withPad: " ", startingAt: 0)) proceeds \(m(d.proceedsEUR))  cost \(m(d.costEUR))  allowable \(m(d.allowable))  \(d.treatment == .excluded ? "[EXCLUDED]" : "")\(d.notes.isEmpty ? "" : "  " + d.notes.joined(separator: "; "))")
}
print("\nANNUAL")
for y in r.years {
    let c = y.computation
    print("\(y.year): proceeds \(m(y.proceeds)) gains \(m(c.gains)) losses \(m(c.losses)) net \(m(c.net)) b/f \(m(c.lossesBroughtForward)) taxable \(m(c.taxable)) CGT \(m(c.tax)) due \(m(y.totalTax)) [15 Dec \(m(y.dueBy15Dec)) / 31 Jan \(m(y.dueBy31Jan))] c/f \(m(c.lossesCarriedForward))\(y.incomplete ? "  INCOMPLETE" : "")")
}
print("\nCHECKS")
for c in r.checks { print("[\(c.severity)] \(c.title): \(c.detail)") }

if let dir = exportDir {
    let urls = try Exporter.writeAll(r, payments: app.payments, to: URL(fileURLWithPath: dir))
    print("\nExported: " + urls.map(\.lastPathComponent).joined(separator: ", "))
}
