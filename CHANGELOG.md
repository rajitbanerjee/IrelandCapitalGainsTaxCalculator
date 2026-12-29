# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Search (ticker, name or ISIN) in Disposals and Holdings.
- Adjustable text size (Settings → Appearance), Large by default.
- Visual Home page: status cards, step cards, key-date tiles, collapsible help.
- Sale details in a right-hand inspector with figure tiles and matched-purchase cards.
- Surcharge / interest field per tax year; balance = tax + surcharge − paid.
- Date pickers for payment and CG1 filing dates, always in YYYY-MM-DD with a calendar pop-over.
- Accessibility: WCAG AA text colours, VoiceOver labels and announcements, larger click targets, Reduce Motion support.

### Changed
- CGT due is rounded up to the whole euro (exact figure still shown); 15 Dec / 31 Jan split uses whole euros.
- Date columns are labelled "(Irish time)".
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
