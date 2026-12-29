# Using the app

The app's **Home** screen has the full guide (⌘?). In short:

1. **First time:** import your full trading history. That means all your Trading 212 exports, plus a CSV of any trades made elsewhere (same columns, see [`Tests/Fixtures/sample-trading212.csv`](../Tests/Fixtures/sample-trading212.csv)).
2. **After trading:** in Trading 212, go to **History → Export**, then drop the CSV onto the app. Overlapping date ranges are fine because duplicates are skipped.
3. Review **Checks**, then the **Dashboard**. Record your payments there too.

**Try it first** with the fictional demo portfolio: drop [`Tests/Fixtures/demo-trading212.csv`](../Tests/Fixtures/demo-trading212.csv) onto the app. If you built from source, you can use a throwaway data folder:

```sh
CGT_DATA_DIR=/tmp/cgt-demo "dist/Ireland Capital Gains Tax Calculator.app/Contents/MacOS/IrelandCGTCalculator"
```

## Keeping your data safe

Data is saved as a single `data.json` file. By default it lives in `~/Library/Application Support/IrelandCapitalGainsTaxCalculator/`.

To protect it, open **Settings (⌘,) → Data → Choose Folder…** and pick a folder your cloud drive syncs, such as `Documents/CGT` with Google Drive. On a new Mac, choose the same folder and click **Open Existing Data**.

A timestamped backup is written to `Backups/` before every import, add or delete. To go back to one, choose **Data → Restore from Backup…** (also in Settings → Data): pick a backup and click **Restore**. Your current data is backed up first and ⌘Z undoes the restore. Separately, and ⌘Z undoes changes one at a time (⇧⌘Z redoes): imports, rate changes, deletions, exclusions, payments and tax rules. If the file changes on disk (for example after a sync), the app reloads it automatically when you switch back to it. Files that a cloud drive still has to download are read in the background with a progress indicator, and **Data → Reload Data** (⇧⌘R) reads them again.

## Command line

```sh
dist/ie-cgt export1.csv export2.csv            # one-off report, nothing saved
dist/ie-cgt --save new-export.csv              # merge into the app's data, then report
dist/ie-cgt --save --export ~/Desktop/cgt      # report on saved data and write CSVs
```

Set `CGT_DATA_DIR=/some/folder` to point the app or CLI at a different data folder, for example for testing.
