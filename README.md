<div align="center">

<img src="docs/images/icon.png" width="128" alt="App icon: a white euro sign with a rising gold arrow on a green tile">

# Ireland Capital Gains Tax Calculator

**Your Irish CGT, worked out from Trading 212 exports.**

A native macOS app: drop in your CSVs, see what you owe and when.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 5.10](https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)
![Runs offline](https://img.shields.io/badge/data-stays%20on%20your%20Mac-2E7D32)

<img src="docs/images/home.png" width="760" alt="Home screen with import status, checks, CGT due, the four steps after trading and key dates">

</div>

## Features

- **Drag and drop imports.** Trading 212 CSVs, duplicates skipped, so overlapping exports are fine.
- **Irish rules built in.** FIFO, the 4-week matching and loss rules, losses carried forward, the €1,270 exemption and the 33% → 31% change on 7 Oct 2026.
- **What to pay and when.** The 15 Dec / 31 Jan split, rounded up to the whole euro as Revenue requires.
- **Every sale explained.** See exactly which purchases each sale was matched with.
- **Checks that fix themselves.** Missing buys or exchange rates are flagged with a one-click fix.
- **Payments and CG1 tracking** per year, with balance and surcharge.
- **Your data, your folder.** One JSON file, automatic backups, and an optional synced folder (Google Drive, iCloud, Dropbox).

<table>
<tr>
<td width="50%"><img src="docs/images/dashboard.png" alt="Dashboard showing CGT due, the 15 Dec and 31 Jan amounts, the full calculation, payments and all years"></td>
<td width="50%"><img src="docs/images/disposals.png" alt="Disposals table with sale details open, showing a sale matched under the 4-week rule and FIFO"></td>
</tr>
<tr>
<td align="center"><sub><b>Dashboard</b>: what you owe, when, and how it was worked out</sub></td>
<td align="center"><sub><b>Disposals</b>: every sale, with the purchases it was matched against</sub></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/holdings.png" alt="Holdings table listing the remaining share lots with cost per share"></td>
<td width="50%"><img src="docs/images/transactions.png" alt="Transactions table with filters for buys, sales and items needing attention"></td>
</tr>
<tr>
<td align="center"><sub><b>Holdings</b>: shares still held, by purchase lot</sub></td>
<td align="center"><sub><b>Transactions</b>: everything imported, searchable and filterable</sub></td>
</tr>
</table>

<sub>Screenshots use the fictional portfolio in <a href="Tests/Fixtures/demo-trading212.csv"><code>Tests/Fixtures/demo-trading212.csv</code></a>.</sub>

It runs entirely on your Mac. The only network request is to the European Central Bank for exchange rates, and it sends only dates and currency codes.

> [!NOTE]
> Calculation aid, not tax advice. Check unusual items (corporate actions, transfers, funds/ETFs) with Revenue guidance or a tax adviser before filing.

## Download

Get the latest `.dmg` from [Releases](../../releases), open it and drag the app into **Applications**. It runs on Apple silicon and Intel Macs with macOS 14 or later.

> [!IMPORTANT]
> **First launch:** this is a custom app, not from the App Store, and it isn't notarised by Apple, so macOS blocks it the first time you open it. To allow it:
> 1. Open the app once and click **Done** on the warning.
> 2. Go to **System Settings → Privacy & Security** and scroll down to **Security**.
> 3. Next to *"Ireland Capital Gains Tax Calculator" was blocked to protect your Mac*, click **Open Anyway**, then confirm with your password or Touch ID.
>
> You only need to do this once per install.

Every push to `main` also builds a DMG, attached to the workflow run under **Actions → CI → Artifacts**.

## Build from source

### Requirements

- macOS 14 or later
- Xcode Command Line Tools (`xcode-select --install`). The full Xcode isn't needed.

### Build and run

```sh
make app     # builds dist/Ireland Capital Gains Tax Calculator.app and dist/ie-cgt
make dmg     # also packages dist/IrelandCapitalGainsTaxCalculator.dmg
make test    # runs the engine self-tests
make clean
```

Drag `dist/Ireland Capital Gains Tax Calculator.app` into Applications. It's ad-hoc signed, so the first time you open it, right-click it and choose **Open**.

## Using it

The app's **Home** screen has the full guide (⌘?). In short:

1. **First time:** import your full trading history. That means all your Trading 212 exports, plus a CSV of any trades made elsewhere (same columns, see [`Tests/Fixtures/sample-trading212.csv`](Tests/Fixtures/sample-trading212.csv)).
2. **After trading:** in Trading 212, go to **History → Export**, then drop the CSV onto the app. Overlapping date ranges are fine because duplicates are skipped.
3. Review **Checks**, then the **Dashboard**. Record your payments there too.

**Try it first** with the fictional demo portfolio: drop [`Tests/Fixtures/demo-trading212.csv`](Tests/Fixtures/demo-trading212.csv) onto the app, ideally with a throwaway data folder:

```sh
CGT_DATA_DIR=/tmp/cgt-demo "dist/Ireland Capital Gains Tax Calculator.app/Contents/MacOS/IrelandCGTCalculator"
```

### Keeping your data safe

Data is saved as a single `data.json` file. By default it lives in `~/Library/Application Support/IrelandCapitalGainsTaxCalculator/`.

To protect it, open **Settings (⌘,) → Data → Choose Folder…** and pick a folder your cloud drive syncs, such as `Documents/CGT` with Google Drive. On a new Mac, choose the same folder and click **Open Existing Data**.

A timestamped backup is written to `Backups/` before every import or delete, and ⌥⌘Z undoes the last change. If the file changes on disk (for example after a sync), the app reloads it automatically when you switch back to it. Files that a cloud drive still has to download are read in the background with a progress indicator, and **Data → Reload Data** (⇧⌘R) reads them again.

## Tax rules implemented

| Rule | Implementation |
|---|---|
| Identity | Shares are matched by ISIN |
| Matching | Shares bought in the 4 weeks **before** a sale are matched first (newest first), then FIFO |
| 4-week loss rule | Loss on a sale followed by a re-purchase of the same ISIN within 4 weeks is ring-fenced: it only reduces a later gain on the re-bought shares |
| Cost / proceeds | Trading 212 `Total` used as-is (already includes stamp duty, PTM levy, FX fees) |
| FX | Each transaction at its own date's rate: the user-set rate if present, otherwise the ECB reference rate as EUR per unit to 4 decimal places, as on the ECB website (previous business day as a fallback) |
| Stock splits | Paired split close/open rows rescale lots, total cost unchanged |
| Annual | Gains − current-year losses − losses brought forward − exemption = taxable. Unused losses carry forward |
| Rates | Configurable by disposal date. Default 33%, 31% from 2026-10-07. Deductions spread pro-rata across rates by default (Settings has "higher-rate gains first") |
| Deadlines | Jan–Nov disposals due 15 Dec. December disposals due 31 Jan of the following year |
| Funds / ETFs | Any ISIN can be **Excluded** (e.g. Irish-domiciled ETFs under exit tax). IE/LU ISINs are flagged for review |

Items that need checking against TCA 1997 s.580/s.581 or a tax adviser:
- the order shares are matched within the 4-week window
- how ring-fenced losses are treated
- how deductions are allocated across the two rates

## Command line

```sh
dist/ie-cgt export1.csv export2.csv            # one-off report, nothing saved
dist/ie-cgt --save new-export.csv              # merge into the app's data, then report
dist/ie-cgt --save --export ~/Desktop/cgt      # report on saved data and write CSVs
```

Set `CGT_DATA_DIR=/some/folder` to point the app or CLI at a different data folder, for example for testing.

## Project layout

```
Package.swift
Makefile
Sources/
  CGTEngine/          calculation library (no UI): import, matching, tax, FX, storage, export
  CGTCalculatorApp/   SwiftUI macOS app
  ie-cgt/             command-line tool
Tests/
  SelfTest/           engine self-tests (`make test`; pass a CSV path to also check your own data)
  Fixtures/           fictional sample and demo data in Trading 212 export format
docs/                 design notes, roadmap and README images
scripts/
  build-app.sh        builds and ad-hoc signs the .app (UNIVERSAL=1 for arm64 + x86_64)
  make-dmg.sh         packages the .app into a drag-to-install DMG
  make-icon.swift     draws the app icon
  make_demo_data.py   generates the demo portfolio used for screenshots
  workbook_to_seed_csv.py  one-time export of an old spreadsheet's Transactions sheet to CSV
```

## Releasing

Tag a version and push it. CI builds a universal DMG and publishes it as a GitHub release:

```sh
git tag v1.0.0 && git push origin v1.0.0
```

## Documentation

- [docs/DESIGN.md](docs/DESIGN.md): goals, architecture, key decisions, UX principles, data model
- [docs/ROADMAP.md](docs/ROADMAP.md): what's done, next, and later
- [CHANGELOG.md](CHANGELOG.md)

## Privacy

Never commit real broker exports, spreadsheets or `data.json`. `.gitignore` excludes `*.csv` (except `Tests/Fixtures/`), `*.xlsx` and `data.json`.
