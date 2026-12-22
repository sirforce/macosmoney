# MacMoney: project brief

## 1. Summary

MacMoney is a native Mac app that replaces Microsoft Money, for people who still keep their finances in Money Plus Sunset Edition. It imports a Money file with its whole history and keeps the way Money works.

- **Version:** 0.14.0, released 22 December 2026
- **Measured:** 22 December 2026
- **Status:** pre-release, open source (MIT), signed and notarized downloads, in daily use by its author
- **Runs on:** macOS 26 (Tahoe) or later
- **Links:** [source](https://github.com/sirforce/macosmoney) · [downloads](https://github.com/sirforce/macosmoney/releases/latest) · [user guide](https://github.com/sirforce/macosmoney/blob/main/docs/user-guide.md)

The structured source for the site's page is `docs/project-page/project.json`. This brief is the short, current layer on top of it.

## 2. Why it exists

Microsoft Money was discontinued years ago and only runs on Windows. MacMoney moves twenty-plus years of records to the Mac without losing any. Importing again is safe, so both can run side by side until the switch is final.

## 3. Features and capabilities

**Getting data in**
- Microsoft Money: reads `.mny` files from Money 2005 through Sunset Edition, read-only, including password-protected ones.
- Bank and card downloads: CSV, Excel and OFX/QFX, with duplicates skipped, existing entries matched, and undo for each import.
- Amazon orders: reads Amazon's own "Request Your Data" export or the output of Amazon Order Extractor (new in 0.14.0).

**Day to day**
- Registers: running balance, flags, splits, transfers, statement balancing, bulk editing and undo.
- Bills & Deposits: recurring items entered, skipped or pre-loaded into the right register.
- Purchases: individual items linked to the card charge that paid for them, each marked business or personal.
- Tags: colored tags shared by transactions and purchase items.
- Find, Payees and Deposit Sources: search across every account, with trends, totals and CSV export.

**Planning and tax**
- Forecast: projected balances, with what-if scenarios drawn against the baseline.
- Business and Schedule C: several businesses, mileage, assets, profit and loss, and a draft Schedule C.
- Tax Prep: review progress, a pre-flight audit, and an export package for an accountant.

**Safety**
- Verified backups, optional AES-256 encryption, per-Mac labels and retention, and a data file check.

## 4. Numbers

| | |
|---|---|
| Swift in the app | 19,716 lines |
| Swift tests | 3,416 lines |
| Java (Money file converter) | 418 lines |
| Shell / Python (tooling) | 343 / 95 lines |
| Unit tests | 98 (92 passed, 6 skipped, 0 failed on 22 December 2026) |
| UI tests | none |
| Data models | 21 |
| Commits | 31, on 10 separate days |
| First commit | 29 October 2026 |
| Versions in the changelog | 10 |
| Documentation | 14 files, 1,924 lines (before this brief) |

Lines are physical lines, including blanks and comments, in files git tracks. The six skipped tests need a real Money or Amazon export, or a file made from one, and are designed to skip without it.

## 5. Types of code

- **Swift:** the Mac app, its tests, the icon drawing and the screenshot privacy check.
- **Java:** a small converter that reads Money's file format and writes JSON.
- **Shell and Python:** build, release, icon and screenshot tooling.

## 6. Architecture

```
.mny file -> Java converter (on a temporary copy) -> JSON -> importer --+
bank files, Amazon exports -> importers with duplicate checks ----------+-> SwiftData store (SQLite)
                                                                              |
                         SwiftUI screens <- in-memory ledger index <----------+
```

- **Frameworks:** SwiftUI, SwiftData, AppKit (`NSTableView` for large lists), Swift Charts, CryptoKit and CommonCrypto.
- **Third-party code:** Sparkle for app updates; Jackcess in the converter.
- **Storage:** one SQLite file on the Mac. Receipts are linked where they are, not copied in.
- **What leaves the device:** no financial data is sent to a service. The app's network use is checking GitHub for updates and downloading them. Backups go to iCloud Drive only if the user picks a folder there.

## 7. How it was built

- It began on 29 October 2026 as a replacement for one person's own Money file.
- Money is stored as whole cents and dates as calendar days, so totals are exact and days never shift.
- Every import can be repeated safely. 0.14.0 extends that across two different Amazon formats.
- Tests use synthetic data. Optional tests run against real exports on the author's machine, which are never committed.
- Public screenshots come from an invented household, and a script reads each picture back to check for personal details.

## 8. Changelog

**0.14.0 (22 December 2026)**
- Imports Amazon Order Extractor output (`orders.json`, its CSV files, or the whole folder) as well as Amazon's official export. The format is detected automatically.
- Matches orders by Amazon order ID in both directions, so importing both formats does not duplicate orders. Tags, notes and charge links are kept.
- Spreads order-level tax, shipping and discounts across the items to the exact cent, so totals can match card charges.
- Links saved PDF invoices (HTML if there is no PDF) as receipts, including on orders imported earlier.
- Skips cancelled and $0 orders.

**Earlier releases**
- 0.13.3 (21 December): double-clicking a register date goes straight to the day.
- 0.13.2 (21 December): Return enters a bill, Esc cancels, and the next bill is selected automatically.
- 0.13.1 (9 December): backups labeled and pruned per Mac; pending edits saved on quit.
- 0.13.0 (8 December): tags, multi-business purchases, bulk register editing, payee rules, Tax Prep.
- 0.12.1 (5 December): automatic updates and fixes, combined notes.
- 0.12 (5 December): first update delivered through the automatic updater.
- 0.11.1 (5 December): automatic updates added.

Two older entries, 0.10 and 0.11, date from 30 October to 25 November 2026. Full history: `CHANGELOG.md`.

## 9. What's planned

In the README's order. None of these has shipped:

1. Purchase rules, so new purchases arrive already classified.
2. Linking card payments to the checking payments that paid them, with a spending report that leaves them out.
3. Hiding a whole order, notes and receipts in the New Purchase sheet, and attachments on any register transaction.
4. Order files from other retailers (lower priority).
5. Saved reports with PDF export.
6. Editable splits, and iCloud sync between Macs.

Corrected in this run: `docs/project-page/` still gave 80 tests and about 18,700 or 18,800 lines of Swift.

## 10. Media

- 33 screenshots in `docs/screenshots/`, 1920 pixels wide. Titles, captions and alt text are in `docs/project-page/project.json`.
- All show invented sample data.
- They were captured on 9 December 2026 for 0.13.1 and not re-captured in this run. None shows the new Amazon Order Extractor import.
- There are no recordings.

## 11. What changed since the last brief

This is the first brief in this format. The comparison is with the site's current page, which shows 0.13.1:

- **New:** Amazon Order Extractor import, duplicate matching across both Amazon formats, and automatic invoice receipts (0.14.0).
- **Improved:** keyboard entry in Bills & Deposits (0.13.2) and date editing in registers (0.13.3).
- **Numbers:** 98 unit tests, was 80; about 19,700 lines of Swift in the app, was about 18,700.
- **Unchanged:** screenshots, platform, license, status and the site's roadmap list.
- **Related page:** the site's Order Extractor page describes its link to MacMoney in the past tense. As of 0.14.0, MacMoney reads that tool's files again.

## 12. Not for the public page

- Real financial files, account details and order data were left out. The optional real-data tests were not run for this brief.
- Signing details and bundle identifiers were left out because the page doesn't need them.
- For Brent to decide: whether to add a screenshot of the Amazon Order Extractor import, using sample data.
