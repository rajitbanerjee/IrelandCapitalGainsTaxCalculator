# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.6.1] - 2026-12-29

### Fixed
- The window no longer freezes (half-drawn and unclickable) after importing a CSV or restoring a backup when the
  data folder is in a cloud drive. Saves, backups and reading imported CSVs now run in the background, in order;
  if a save is slow the status bar shows "Saving…" and the app stays usable. Pending saves finish before quitting.

## [1.6.0] - 2026-12-29

### Added
- Data → Restore from Backup… (also in Settings → Data): lists backups newest first with their time and
  transaction count, and restores the one you pick. Your current data is backed up first, ⌘Z undoes it,
  and fetched exchange rates are kept.

## [1.5.0] - 2026-12-29

### Changed
- Undo is now a full undo/redo stack in the standard Edit menu: ⌘Z undoes changes one at a time
  (e.g. several "Use ECB Rate" clicks), ⇧⌘Z redoes. Covers imports, adding/deleting transactions,
  FX rate changes, exclusions, payments (typing in a field undoes as one step) and tax rules.
  Replaces the single-step ⌥⌘Z "Undo Last Change". Fetched exchange rates are kept when undoing.

## [1.4.0] - 2026-12-29

### Fixed
- ECB rates load in well under a second: they now come from the ECB's daily history file
  (the Data API, which can take 20-30 s, is only a fallback). Rates for every trade are cached,
  including ones with your own rate, so "Use ECB Rate" is instant.
- While a rate is being fetched, its cell shows "Fetching…" instead of "missing", and the status bar
  spinner and message are easier to see.

### Changed
- Shorter README; details moved to `docs/USAGE.md`, `docs/TAX-RULES.md` and `docs/DEVELOPMENT.md`.

## [1.3.0] - 2026-12-29

### Changed
- ECB rates are used as EUR per unit rounded to 4 decimal places, matching the ECB website (e.g. 1 / 1.0939 USD = 0.9142). Your own rates are used and shown as entered.

### Fixed
- "Use ECB Rate" now fetches the ECB rate when it isn't cached yet, instead of showing "missing".

## [1.2.0] - 2026-12-29

### Added
- Zoom with ⌘+ / ⌘− (and ⌘=), ⌘0 for the default size; three more text sizes (Small, Largest, Huge).
- Data → Reload Data (⇧⌘R).

### Changed
- Trade dates and times are shown in UTC everywhere (tables, sale details, Add Transaction, CSV exports), matching Trading 212.

### Fixed
- The app no longer freezes when opening a data folder in a cloud drive (e.g. Google Drive on a new Mac). The data file is read
  in the background through file coordination, with a loading overlay, a 90-second timeout and a clear message; saving is
  paused while loading so nothing can be overwritten. Writes are coordinated too.
- A data file that exists but can't be read is reported instead of being treated as an empty folder.

## [1.1.0] - 2026-12-29

### Added
- Downloadable DMG: `make dmg`; CI builds a universal DMG on every push and publishes a GitHub release for `v*` tags.
- README logo, dark-mode screenshots and feature list; fictional demo portfolio (`Tests/Fixtures/demo-trading212.csv`, `scripts/make_demo_data.py`).
- Search (ticker, name or ISIN) in Disposals and Holdings.
- Adjustable text size (Settings → Appearance), Large by default.
- Visual Home page: status cards, step cards, key-date tiles, collapsible help.
- Sale details in a right-hand inspector with figure tiles and matched-purchase cards.
- Surcharge / interest field per tax year; balance = tax + surcharge − paid.
- Date pickers for payment and CG1 filing dates, always in YYYY-MM-DD with a calendar pop-over.
- Accessibility: WCAG AA text colours, VoiceOver labels and announcements, larger click targets, Reduce Motion support.

### Changed
- CI: clone the SHA-256 repository with plain git (actions/checkout can't) and build on the macos-26 runner.
- Dashboard calculation and payments panels use a shared card style.
- CGT due is rounded up to the whole euro (exact figure still shown); 15 Dec / 31 Jan split uses whole euros.
- Trade dates and times are shown in UTC, as in Trading 212 exports; tax years and deadlines still use Irish dates.
- "Excluded" shown as a tag next to the name instead of a mostly empty Tax column.
- Return wording now refers to CG1.
- Disposals details inspector is hidden until a sale is selected.

### Fixed
- Home "More help" content now lines up with its section titles.
- Transactions table no longer jumps when a filter matches nothing.
- Home step cards have equal heights.

## [1.0.0] - 2026-12-29

### Added
- Trading 212 CSV import matched by header name (supports `Time (UTC)`), with duplicate detection.
- Irish CGT engine: 4-week matching, FIFO, ring-fenced 4-week losses, stock splits, loss carry-forward,
  €1,270 exemption, configurable rates (33%, 31% from 2026-10-07), 15 Dec / 31 Jan payment split.
- ECB exchange rates with per-transaction overrides.
- macOS app with Home guide, Dashboard, Disposals, Holdings, Transactions, Checks and Settings.
- Undo, automatic backups, user-chosen data folder (cloud-sync friendly), reload on external change.
- CSV export and `ie-cgt` command-line tool.
