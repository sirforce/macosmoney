# Release Notes

Newest first. `tools/release/publish.sh` copies a version's section into its GitHub release and into the update window MacMoney shows, so write each entry for someone using the app.

## 0.12.1

Everything from 0.11.1 and 0.12 in one place:

- **Automatic updates:** MacMoney checks for new versions and offers to install them, keeping your data and backups. You can also choose MacMoney ▸ Check for Updates… at any time. Updates are signed, and MacMoney installs only ones signed by this project. If you're on 0.10 or 0.11, install this version from the disk image once; after that, updates arrive by themselves.
- The **Status** label in the transaction form no longer wraps one letter group per line.
- For anyone building from source: running the tests no longer opens your real data file or the full MacMoney window (the test run uses an empty in-memory store instead).
- For anyone building from source: the build no longer shows two Swift concurrency warnings from the ledger index.
- For anyone building from source: Xcode no longer fails with "unable to type-check this expression in reasonable time" in `Forecast.swift` (fixed in 0.10).

## 0.12

- The first update delivered through MacMoney's automatic updater. If you're running 0.11.1, MacMoney offers it by itself or when you choose MacMoney ▸ Check for Updates….
- For anyone building from source: running the tests no longer opens your real data file or the full MacMoney window. The test run uses an empty in-memory store instead.

## 0.11.1

- **Automatic updates:** MacMoney checks for new versions and offers to install them, keeping your data and backups. You can also choose MacMoney ▸ Check for Updates… at any time. Updates are signed, and MacMoney installs only ones signed by this project.
- The **Status** label in the transaction form no longer wraps one letter group per line.
- Fixed in 0.10 and noted here for anyone building from source: Xcode no longer fails with "unable to type-check this expression in reasonable time" in `Forecast.swift`.

## 0.11

- **Try it with sample data:** `MacMoney --demo` opens an invented household (five years of history, ending today) in its own data folder. Your real data, backups and restores are never touched in demo mode.
- **Assets per business:** record equipment and each tax year's depreciation from your accountant's schedule. The amounts go on Schedule C line 13, Profit & Loss and the CSV export.
- Backups now include the asset list, and older backups restore into this version.
- Screenshots of every screen in the README.

## 0.10

- **Bank and card downloads:** import CSV, Excel and OFX/QFX/QBO files from Bank of America, Chase, American Express, Discover and most other banks. Drop a file or a folder. Re-importing never adds duplicates, keeps your edits and leaves deleted rows deleted, and each import can be undone.
- **Purchases:** import Amazon order history, itemize other receipts, tag items business or personal and link them to the card charges that paid for them.
- **Set Balance** for an account, **search across all accounts**, and accounts you can reorder in the sidebar.
- **Faster editing in the register:** double-click a cell to edit that field, press Return in the Amount or Num field to save, and use ⌘Z / ⇧⌘Z to undo and redo register changes (edits, new and deleted transactions, cleared marks, flags, voids). A transfer's other side is undone with it.
