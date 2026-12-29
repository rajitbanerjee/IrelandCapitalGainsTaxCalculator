# Design

## Goals

1. **Correct Irish CGT figures from raw broker exports.** No manual spreadsheet maths, and no average-cost shortcuts.
2. **Explainable.** Every disposal shows which purchases it was matched against, so a figure can be checked by hand.
3. **Local and private.** No accounts, no servers, no telemetry. The only network request is to the ECB for exchange rates, and it contains only dates and currency codes.
4. **Low effort to keep up to date.** Drop the latest export onto the app. Duplicates, FX rates and recalculation are handled automatically.

Non-goals (for now): exit tax for funds and ETFs, dividends and withholding tax, joint assessment, other brokers' formats, filing returns.

## Architecture

```
┌──────────────────────┐   ┌──────────────┐
│ CGTCalculatorApp     │   │ ie-cgt (CLI) │
│ SwiftUI views        │   └──────┬───────┘
│ AppModel (state)     │          │
└──────────┬───────────┘          │
           └─────────┬────────────┘
                ┌────▼─────┐
                │ CGTEngine│  pure Swift, no UI
                └────┬─────┘
   Importer ─ Engine ─ FX (ECB) ─ Store (JSON) ─ Exporter (CSV)
```

| Module | Responsibility |
|---|---|
| `Importer` | Parses Trading 212 CSVs. Columns are matched **by header name**, so added or reordered columns don't break import. Builds de-duplication keys from the broker `ID` plus the transaction kind. |
| `Engine` | Pure function `transactions + settings + FX → Report`: disposals, annual summaries, open lots, checks. Always recomputes from scratch (milliseconds for thousands of rows), so there is no stale state. |
| `FX` | ECB daily reference rates, cached in the data file. Rates are looked up by Irish calendar day, falling back up to 7 days for weekends and holidays. A per-transaction override wins. |
| `Store` | One JSON file (`data.json`) in a configurable folder. Writes are atomic. A timestamped backup is taken before destructive operations, and the newest 30 are kept. |
| `Exporter` | CSV output for records or an accountant. |
| `AppModel` | Main-actor observable state: import, undo stack, banners, data-folder switching, reload on external change. |

### Key decisions

| Decision | Why |
|---|---|
| Use Trading 212 `Total` as-is | It already includes stamp duty, PTM levy and FX fees. Adding the fee columns again double-counts them (a bug found in an earlier spreadsheet approach). |
| Match by ISIN, not ticker | Tickers and names change; ISINs are stable. |
| Times treated as UTC, tax dates in Europe/Dublin | Trading 212 exports UTC. Tax-year and 4-week boundaries follow Irish dates. |
| Store everything in one JSON file | Easy to back up, sync with a cloud drive, inspect, and recover. The data volume is tiny. |
| Pointer file for a custom data folder | `data-folder-location.txt` in the default folder, so the app and CLI agree on where data lives. |
| Self-test executable instead of XCTest | Builds with Command Line Tools only. It can be moved to XCTest/swift-testing once Xcode is required anyway (CI has it). |
| Conservative default for two-rate years | Pro-rata allocation of losses and exemption across 33%/31% gains. "Higher-rate first" is available but opt-in until confirmed. |

## UX principles applied

Based on the Apple Human Interface Guidelines (macOS) and Nielsen Norman Group's 10 usability heuristics.

| Principle | Where it shows up |
|---|---|
| Visibility of system status | Banner after every import, delete or export. Status bar shows FX fetching and the data folder. The Checks badge shows the issue count. |
| Match the real world | Plain-English labels ("Pay by 15 Dec"), euro formatting, Irish dates. |
| User control and freedom | Multi-level undo and redo through the standard Edit menu (⌘Z / ⇧⌘Z, plus a banner button), confirmations for destructive actions, automatic backups. |
| Consistency and standards | Standard sidebar with grouped sections, toolbar search, Settings at ⌘,, File/View/Help menus, ⌘1–⌘6 to switch screens, ⌘+ / ⌘− / ⌘0 zoom. |
| Error prevention | Duplicate-safe import, a data file that fails to load is never overwritten, IE/LU funds flagged for review. |
| Recognition over recall | Built-in Home guide, short status tags with full-text tooltips, a "Needs attention" filter. |
| Efficiency | Drag and drop, keyboard shortcuts, sortable columns, one-click fixes in Checks. |
| Calm first view | Sale details inspector opens only when a sale is selected. |
| Minimalist design | Repeated values hidden (only "Excluded" is shown, not "CGT" on every row; rate only in the calculation box). |
| Help users recover from errors | Each check explains the problem and the fix, with a button where one exists. |
| Help and documentation | Home screen, Help menu, README. |
| Accessibility | Text colours meet WCAG AA 4.5:1 in light mode (darker green/red/orange; system shades in dark mode). Adjustable text size. VoiceOver labels on icon-only buttons, combined summary cards, spoken banners. Click targets at least 22 pt. Respects Reduce Motion. Gains/losses shown by sign as well as colour. |

## Data model (`data.json`)

```jsonc
{
  "transactions": [ { "id": "EOF123|buy", "kind": "buy", "time": "...", "isin": "...",
                      "shares": 10, "total": 1500.0, "totalCurrency": "EUR", "fxToEUR": null, ... } ],
  "treatments":   { "IE00...": "Excluded" },
  "payments":     { "2026": { "amountPaid": 0, "datePaid": "", "returnFiled": "" } },
  "settings":     { "annualExemption": 1270, "rates": [...], "lossAllocation": "proRata" },
  "fx":           { "rates": { "USD": { "2026-01-02": 0.8532 } } },
  "nextSeq": 171
}
```

## Testing

`make test` runs `Tests/SelfTest`, which covers:
- timestamp formats (including Irish Summer Time)
- FIFO across lots
- 4-week matching before a sale, and the ring-fenced loss after one
- splits
- the December payment split
- 3-year loss carry-forward
- two-rate allocation
- de-duplication, and no fee double-counting
- unmatched-sale detection
- the fake fixture file

Pass a CSV path to also check your own history locally. It's never committed.
