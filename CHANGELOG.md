# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-29

### Added
- Trading 212 CSV import matched by header name (supports `Time (UTC)`), with duplicate detection.
- Irish CGT engine: 4-week matching, FIFO, ring-fenced 4-week losses, stock splits, loss carry-forward,
  €1,270 exemption, configurable rates (33%, 31% from 2026-10-07), 15 Dec / 31 Jan payment split.
- ECB exchange rates with per-transaction overrides.
- macOS app with Home guide, Dashboard, Disposals, Holdings, Transactions, Checks and Settings.
- Undo, automatic backups, user-chosen data folder (cloud-sync friendly), reload on external change.
- CSV export and `ie-cgt` command-line tool.
