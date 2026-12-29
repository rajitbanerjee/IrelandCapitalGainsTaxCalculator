# Ireland Capital Gains Tax Calculator

A native macOS app that turns Trading 212 CSV exports into Irish Capital Gains Tax figures. It handles:
- FIFO share matching and the 4-week rules
- losses carried forward and the €1,270 annual exemption
- the 33% → 31% rate change (7 Oct 2026)
- the 15 Dec / 31 Jan payment split

It runs entirely on your Mac. The only network request is to the European Central Bank for exchange rates, and it sends only dates and currency codes.

> Calculation aid, not tax advice. Check unusual items (corporate actions, transfers, funds/ETFs) with Revenue guidance or a tax adviser before filing.

## Requirements

- macOS 14 or later
- Xcode Command Line Tools (`xcode-select --install`). The full Xcode isn't needed.

## Build and run

```sh
make app     # builds dist/Ireland Capital Gains Tax Calculator.app and dist/ie-cgt
make test    # runs the engine self-tests
make clean
```

Drag `dist/Ireland Capital Gains Tax Calculator.app` into Applications. It's ad-hoc signed, so the first time you open it, right-click it and choose **Open**.

## Using it

The app's **Home** screen has the full guide (⌘?). In short:

1. **First time:** import your full trading history. That means all your Trading 212 exports, plus a CSV of any trades made elsewhere (same columns, see [`Tests/Fixtures/sample-trading212.csv`](Tests/Fixtures/sample-trading212.csv)).
2. **After trading:** in Trading 212, go to **History → Export**, then drop the CSV onto the app. Overlapping date ranges are fine because duplicates are skipped.
3. Review **Checks**, then the **Dashboard**. Record your payments there too.

### Keeping your data safe

Data is saved as a single `data.json` file. By default it lives in `~/Library/Application Support/IrelandCapitalGainsTaxCalculator/`.

To protect it, open **Settings (⌘,) → Data → Choose Folder…** and pick a folder your cloud drive syncs, such as `Documents/CGT` with Google Drive. On a new Mac, choose the same folder and click **Open Existing Data**.

A timestamped backup is written to `Backups/` before every import or delete, and ⌥⌘Z undoes the last change. If the file changes on disk (for example after a sync), the app reloads it automatically when you switch back to it.

## Tax rules implemented

| Rule | Implementation |
|---|---|
| Identity | Shares are matched by ISIN |
| Matching | Shares bought in the 4 weeks **before** a sale are matched first (newest first), then FIFO |
| 4-week loss rule | Loss on a sale followed by a re-purchase of the same ISIN within 4 weeks is ring-fenced: it only reduces a later gain on the re-bought shares |
| Cost / proceeds | Trading 212 `Total` used as-is (already includes stamp duty, PTM levy, FX fees) |
| FX | Each transaction at its own date's rate: the user-set rate if present, otherwise the ECB reference rate (previous business day as a fallback) |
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
  Fixtures/           fake sample data in Trading 212 export format
docs/                 design notes and roadmap
scripts/
  build-app.sh        builds and ad-hoc signs the .app
  make-icon.swift     draws the app icon
  workbook_to_seed_csv.py  one-time export of an old spreadsheet's Transactions sheet to CSV
```

## Documentation

- [docs/DESIGN.md](docs/DESIGN.md): goals, architecture, key decisions, UX principles, data model
- [docs/ROADMAP.md](docs/ROADMAP.md): what's done, next, and later
- [CHANGELOG.md](CHANGELOG.md)

## Privacy

Never commit real broker exports, spreadsheets or `data.json`. `.gitignore` excludes `*.csv` (except `Tests/Fixtures/`), `*.xlsx` and `data.json`.
