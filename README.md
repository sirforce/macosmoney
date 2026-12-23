# MacMoney

**Version 0.19.0** (pre-release)

A native macOS replacement for **Microsoft Money Plus Sunset Edition**. It imports your `.mny` file with its whole history and keeps the way Money works: registers, flags, bills & deposits, payee reports and forecasting. It also adds things Money never had, including custom tags across registers and purchases, multi-business Schedule C tracking, automated payee rules, and a Tax Prep workspace with accountant export packages.

Money was discontinued years ago and only runs on Windows. MacMoney lets you move to the Mac without losing twenty years of transactions. Because re-importing is safe, you can keep running both side by side until you're ready to switch.

> MacMoney is an independent project. It is not affiliated with or endorsed by Microsoft. "Microsoft Money" is a trademark of Microsoft Corporation.

![The forecast with a what-if scenario drawn over the baseline](docs/screenshots/forecast-what-if.png)

| | |
|---|---|
| ![Checking register](docs/screenshots/register-checking.png) | ![Register multiselect bulk actions and tags](docs/screenshots/register-bulk-tags.png) |
| ![By Tag explorer with deduplicated totals](docs/screenshots/tags-by-tag.png) | ![Itemized purchase with business picker and tags](docs/screenshots/purchases-itemized.png) |
| ![Schedule C with Audit Clear badge and Accountant Package](docs/screenshots/schedule-c.png) | ![Tax Prep review progress dashboard](docs/screenshots/tax-prep-progress.png) |

Every picture shows invented sample data. [All 33 screenshots](docs/project-page/README.md#screenshots)

## Download

Download the latest signed and Apple-notarized DMG from **[GitHub Releases](https://github.com/sirforce/macosmoney/releases/latest)**, open it, and drag **MacMoney** to Applications.

MacMoney includes automatic updates via Sparkle (`MacMoney ▸ Check for Updates…`), so future releases install in place while keeping your data and backups untouched.

## Features

| Area | What you get |
|---|---|
| **Import from Money** | Reads `.mny` files from Money 2005 through Sunset Edition (read-only). Brings in accounts, categories, payees, transactions, splits, transfers, flags and recurring bills. Re-import as often as you like: Money's records update in place and anything you added in MacMoney is kept. |
| **Bank & card downloads** | Import CSV, Excel and OFX/QFX downloads from Bank of America, Chase, American Express, Discover and most other banks. Drop a file or a whole folder. Saved **Payee Rules** automatically assign business/personal status, category, Schedule C line and tags on import. Re-import as often as you like: nothing is added twice, your edits are kept, deleted rows stay deleted, and payments already in the account are matched instead of duplicated. Every import can be undone. |
| **Registers** | One register per account with running balance, cleared/reconciled status (click to toggle), flags with a note and action date, voids, transfers, split display and inline tag pills. Full multi-selection with a floating **bulk action bar** (Business/Personal/Clear, Category, Tags, Cleared, Flag) with single-step `⌘Z` undo and `B` / `P` / `T` review shortcuts. Filter by status (Unreconciled, Flagged, Uncleared), Business & Review (`Needs Review`, `All Business`, specific business, `Personal`), Tax Year or custom date range, and Tags (Match Any / Match All / Untagged), plus filtered CSV export. **Balance Account** reconciles against a statement and beeps when the difference reaches zero. Fast with 10,000+ rows. |
| **Tags & Tag Management** | Global, color-coded custom tags shared across register transactions and purchase items. Add or create tags inline while editing, via the Tag Editor popover (`T`), right-click context menus, or bulk selection. The **Tags** sidebar hub includes a sortable **All Tags** manager (create, rename, recolor, merge, delete, usage counts) and a **By Tag** explorer with period, business and source filters, where you can right-click selected rows to set Business, Schedule C line or Category. |
| **Purchases** | What you buy, item by item, from any store. Enter a purchase by hand, itemize a card charge right from the register, or import your Amazon order history from either Amazon's official "Request Your Data" export or the Amazon Order Extractor (`orders.json` / CSVs, with automatic PDF invoice attachment and cross-format deduplication, linked automatically to the card charges that paid for it). Press `B` or `P` to mark items business or personal, pick any active business directly on the item, assign a Schedule C line, tags and purpose, and attach notes, URLs and receipt files. Business purchase items roll straight into each business's Schedule C and P&L using the linked charge date without double-counting the card charge. |
| **Accounts** | Bank, credit card, investment and loan accounts. Create, edit, close (read-only) or delete them, and drag them into the order you want. **Set Balance** brings an account in line with the bank. Closed Money accounts import as read-only history. |
| **Find** | Search every transaction in every account, with a "memo only" option, period filter, and multi-select bulk editing (Business/Personal, Category, Tags). Double-click a result to jump to it in its register. |
| **Payees & Deposit Sources** | Every payee, or only the people and companies who pay you, with use counts, this year's and all-time totals. Select one or many for a trend chart, totals by year and category, every transaction with bulk actions, and CSV export. Save any payee's defaults as a **Payee Rule** to auto-tag future imports or retroactively apply to existing unreviewed rows. Back/forward history and **saved presets** recall selections and filters in one click. |
| **Bills & Deposits** | Recurring items (weekly, twice a month, monthly, yearly and more) that keep their day of the month. Sort, edit the next due date and frequency, enter or skip occurrences, or pre-load everything due into the right register. Optionally flag entries as "auto-pay scheduled". |
| **Forecast** | Today's balance, plus entries you've already entered ahead of time, plus bills and deposits not yet entered, without double counting. Choose 3–36 months or a custom date range. **What-if scenarios** (one-time or recurring amounts, changed or stopped bills) are drawn over the baseline with the difference shown. Hover the chart to see what moves the balance each day; click to highlight those transactions; double-click to open one. |
| **Business, Schedule C & Tax Prep** | Manage multiple active (and archived) businesses side by side. Link whole accounts, tag individual register transactions, or roll up itemized business purchases (using linked charge dates without double-counting). Supports business-use %, 50% meals, vehicles (standard mileage or actual expenses with a trip log), the home office (simplified or Form 8829, line 30), and an asset/depreciation schedule (line 13) with CSV import. Includes a dedicated **Tax Prep** hub with a Review Progress dashboard, **Schedule C Pre-Flight Audit**, Category & Schedule C Line Matrix, NY/State tax starter tags, and one-click **Accountant Export Packages** (multi-CSV folder + printable US-Letter PDF). |
| **Backup & restore** | Verified point-in-time backups: manual, automatic when the app quits (each time, daily, weekly or monthly), keep the last *N* per Mac, optionally **AES-256 encrypted** and optionally in iCloud Drive. Backups label which Mac created them, include tags, payee rules and multi-business data, and backups from older versions migrate cleanly on restore. A safety backup is taken before every import and every restore. **Check Data File** looks for database damage and bookkeeping inconsistencies. |

See the **[User Guide](docs/user-guide.md)** for a full walkthrough.

## Requirements

- macOS 26 (Tahoe) or later
- Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) to build
- A Java runtime, version 8 or later, to import `.mny` files (`brew install openjdk`, or any JDK). Not needed once your data is imported.

## Build and run

```sh
git clone <this repo> && cd macosmoney/App
xcodegen generate                 # creates MacMoney.xcodeproj from project.yml
xcodebuild -project MacMoney.xcodeproj -scheme MacMoney -configuration Release \
           -derivedDataPath build/DD build
open build/DD/Build/Products/Release/MacMoney.app
```

Or open `App/MacMoney.xcodeproj` in Xcode and press Run. The first build downloads the Money converter's Java libraries from Maven Central and checks their checksums (see [`tools/mny-export/build.sh`](tools/mny-export/build.sh)).

Use the **Release** configuration for day-to-day use; it's much faster with large registers.

To produce a signed, notarized app and DMG and install it in `/Applications`, use `tools/release/release.sh`; `tools/release/publish.sh` publishes it as an automatic update. See **[Releasing](docs/releasing.md)**.

## Try it with sample data

No Money file? Start the app with `--demo` to explore an invented household with five years of history: paychecks, a mortgage, a car loan, credit cards, a freelance business and its Schedule C.

```sh
open build/DD/Build/Products/Release/MacMoney.app --args --demo
```

The sample data lives in its own folder and never touches your real data. See **[Sample Data & Screenshots](docs/demo-and-screenshots.md)**.

## Getting your data in

1. In Money on Windows, make sure the file is saved and closed. Copy the `.mny` file to your Mac.
2. In MacMoney choose **File ▸ Import from Microsoft Money…** (⇧⌘I) and pick the file. Password-protected files are supported.
3. The import summary compares each account's balance with what Money stored, so you can check it to the cent.

The original file is copied before it's read and is never modified. Details: **[Importing from Money](docs/importing-from-money.md)**.

## Where your data lives

| What | Where |
|---|---|
| Data file | `~/Library/Application Support/MacMoney/MacMoney.store` (SQLite, via SwiftData) |
| Backups | `~/Library/Application Support/MacMoney/Backups/` by default (configurable, for example iCloud Drive). Optionally encrypted. |
| Backup password | Your login keychain (item "MacMoney backup password") |
| Settings | `defaults read io.github.macmoney.MacMoney` |

Your financial data never leaves your Mac. The only network request MacMoney makes is checking GitHub for optional app updates via Sparkle (`appcast.xml`). At build time, the Money converter fetches its open-source Java libraries from Maven Central with SHA-256 verification.

## Documentation

- [User Guide](docs/user-guide.md): every screen and feature
- [Changelog](CHANGELOG.md): structured version history
- [Release Notes](docs/release-notes.md): user-facing notes for each release
- [Importing from Money](docs/importing-from-money.md): the converter, re-import rules and troubleshooting
- [Backup & Restore](docs/backup-and-restore.md): automatic backups, restoring, data file checks
- [Home Office](docs/home-office.md): business use of the home, both IRS methods side by side
- [Vehicle Costs and Mileage](docs/vehicle-costs.md): fuel, insurance, repairs and registration, and payee rules that assign them
- [Importing Mileage from MileIQ](docs/importing-mileage.md): bringing in drives, and importing again after corrections
- [Importing Assets and Depreciation](docs/importing-assets.md): bringing in an existing depreciation schedule, with notes for AI agents
- [Schedule C & Businesses](docs/schedule-c.md): setting up businesses, tagging, vehicles, Tax Prep and reports
- [Architecture](docs/architecture.md): code layout, data model, performance design
- [Money File Format Notes](docs/money-file-format.md): what we learned about Money's internal schema
- [Releasing](docs/releasing.md): signing, notarizing, the DMG, automatic updates and the app icon
- [Sample Data, Screenshots and the Project Page](docs/demo-and-screenshots.md): demo mode, how the pictures are made, and what to update when a feature ships
- [Project page details](docs/project-page/README.md): features, technical highlights and every screenshot in one place
- [Portfolio Update Brief (0.13.0)](docs/project-page/update-brief-0.13.0.md): release summary for updating an external portfolio site
- [Contributing](CONTRIBUTING.md)

## Project layout

```
App/                      SwiftUI + SwiftData macOS app (XcodeGen project in project.yml)
  MacMoney/Models/        Data model (accounts, entries, bills, businesses, purchases, tags, payee rules, presets…)
  MacMoney/Import/        Runs the converter and merges its JSON into the store
  MacMoney/BankImport/    Bank & card CSV/Excel/OFX/QFX importers and payee rule matching
  MacMoney/Purchases/     Amazon & manual purchase import, charge linking and purchase editing
  MacMoney/Demo/          Sample data (--demo) and the screenshot tour
  MacMoney/Support/       Ledger index, forecast, Schedule C, Tax Prep & accountant export, backups, date/money helpers
  MacMoney/Views/         Screens (Registers, Tags, Purchases, Business/Tax Prep…); FastTable.swift powers large lists
  MacMoneyTests/          Unit tests (import tests use your own export and skip without one)
tools/mny-export/         Read-only Java converter: .mny → JSON (Jackcess)
tools/icon/               The app icon, drawn in code, and the script that renders every size
tools/release/            Release scripts: sign, notarize, DMG, GitHub release and Sparkle appcast
tools/demo/               Screenshot script and the check that keeps personal details out of pictures
docs/                     Documentation
```

## Tests

```sh
cd App
xcodebuild -project MacMoney.xcodeproj -scheme MacMoney -derivedDataPath build/DD test
```

Most tests use synthetic data. The import tests need a real export and are skipped without one:

```sh
java -jar ../tools/mny-export/mny-export.jar ~/path/file.mny /tmp/export.json
TEST_RUNNER_MACMONEY_EXPORT=/tmp/export.json \
  xcodebuild -project MacMoney.xcodeproj -scheme MacMoney -derivedDataPath build/DD test
```

If Money itself stores a wrong reconciled balance for an account, list it so the balance check skips it: `TEST_RUNNER_MACMONEY_KNOWN_MISMATCHES="Account A,Account B"`.

## Roadmap

Planned, roughly in order:

1. **Purchase rules**: vendor and department defaults (for example "this vendor is always business, this line") so new purchase imports arrive already tagged.
2. **Card and bank follow-ups**: link card payments to the checking payments that paid them, and a spending report that leaves out linked payments.
3. **Smaller purchase & register improvements**: hide a whole order, notes and receipts in the New Purchase sheet, attachments on any register transaction.
4. **Other retailers' order files** (lower priority; manual entry and Itemize Purchase cover them for now).
5. **Saved reports** with PDF export (spending by category, income vs. expense, net worth).
6. **Editable splits** and **iCloud sync** between Macs (the data model is already CloudKit-compatible).

## Privacy note for contributors

Never commit real financial data. `.gitignore` excludes `*.mny`, exports, data files, backups and screenshots. Use synthetic data in tests. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 Brent Ferree.
