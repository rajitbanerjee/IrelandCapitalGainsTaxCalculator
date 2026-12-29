# Roadmap

## Done (v1.0)
- Trading 212 CSV import (header-based, duplicate-safe)
- Irish share matching: 4-week rules, then FIFO; stock splits
- Annual CGT: losses, carry-forward, exemption, two rates in 2026, 15 Dec / 31 Jan split
- ECB exchange rates with per-transaction overrides
- macOS app: Home guide, Dashboard, Disposals with matching detail, Holdings, Transactions, Checks with one-click fixes
- Undo, automatic backups, user-chosen (cloud-syncable) data folder, reload on external change
- CSV export and a CLI

## Next
- [ ] Move the self-tests to swift-testing (requires Xcode in CI; already available on GitHub runners)
- [ ] XLSX export
- [ ] Verify the open tax points with Revenue's Tax and Duty Manual (Part 19) and adjust:
  - order of matching inside the 4-week window
  - ring-fenced loss treatment when the re-bought shares are also sold at a loss
  - allocation of losses and exemption across rates
- [ ] Notarised, Developer ID–signed release build

## Later / ideas
- Exit tax panel for Irish/EU ETFs (deemed disposal dates, 41%/38% rate)
- Dividend and withholding-tax summary for Form 11
- Other broker formats (Degiro, IBKR, Revolut)
- Spouse or civil partner support (separate exemptions per person)
- Corporate actions beyond splits (mergers, spin-offs)
