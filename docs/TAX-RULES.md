# Tax rules

| Rule | Implementation |
|---|---|
| Identity | Shares are matched by ISIN |
| Matching | Shares bought in the 4 weeks **before** a sale are matched first (newest first), then FIFO |
| 4-week loss rule | Loss on a sale followed by a re-purchase of the same ISIN within 4 weeks is ring-fenced: it only reduces a later gain on the re-bought shares |
| Cost / proceeds | Trading 212 `Total` used as-is (already includes stamp duty, PTM levy, FX fees) |
| FX | Each transaction at its own date's rate: the user-set rate if present, otherwise the ECB reference rate (from the ECB daily history file) as EUR per unit to 4 decimal places, as on the ECB website (previous business day as a fallback) |
| Stock splits | Paired split close/open rows rescale lots, total cost unchanged |
| Annual | Gains − current-year losses − losses brought forward − exemption = taxable. Unused losses carry forward |
| Rates | Configurable by disposal date. Default 33%, 31% from 2026-10-07. Deductions spread pro-rata across rates by default (Settings has "higher-rate gains first") |
| Deadlines | Jan–Nov disposals due 15 Dec. December disposals due 31 Jan of the following year |
| Funds / ETFs | Any ISIN can be **Excluded** (e.g. Irish-domiciled ETFs under exit tax). IE/LU ISINs are flagged for review |

Items that need checking against TCA 1997 s.580/s.581 or a tax adviser:
- the order shares are matched within the 4-week window
- how ring-fenced losses are treated
- how deductions are allocated across the two rates

It's a calculation aid, not tax advice. Check unusual items (corporate actions, transfers, funds/ETFs) with Revenue guidance or a tax adviser before filing.
