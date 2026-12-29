# Development

## Requirements

- macOS 14 or later
- Xcode Command Line Tools (`xcode-select --install`). The full Xcode isn't needed.

## Build and run

```sh
make app     # builds dist/Ireland Capital Gains Tax Calculator.app and dist/ie-cgt
make dmg     # also packages dist/IrelandCapitalGainsTaxCalculator.dmg
make test    # runs the engine self-tests
make clean
```

Drag `dist/Ireland Capital Gains Tax Calculator.app` into Applications.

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
git tag v1.4.0 && git push origin v1.4.0
```

Every push to `main` also builds a DMG, attached to the workflow run under **Actions → CI → Artifacts**.

## Privacy

Never commit real broker exports, spreadsheets or `data.json`. `.gitignore` excludes `*.csv` (except `Tests/Fixtures/`), `*.xlsx` and `data.json`.
