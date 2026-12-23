# MacMoney: project page details

This folder is the source for the MacMoney page on the portfolio site. `project.json` has the same content in structured form; see [Sample Data, Screenshots and the Project Page](../demo-and-screenshots.md) for how it's kept up to date.

> Every screenshot shows invented sample data. No real person, account or amount appears.

**A native macOS replacement for Microsoft Money.**

MacMoney is a native Mac app for people who still keep their finances in Microsoft Money Plus Sunset Edition. It imports a Money file with its whole history, keeps the way Money works (registers, flags, bills and deposits, payee reports, forecasting) and adds what Money never had: safe bank-download imports, item-level purchases, what-if scenarios and Schedule C tracking for a home business.

![Forecast chart with a what-if scenario line dipping below the dashed baseline](../screenshots/forecast-what-if.png)

| | |
|---|---|
| **Status** | Pre-release, version 0.19.0 |
| **Platform** | macOS 26 (Tahoe) or later |
| **License** | MIT |
| **Role** | Solo project: design, development and documentation |
| **Source** | https://github.com/sirforce/macosmoney |
| **Built with** | Swift, SwiftUI, SwiftData (SQLite), AppKit (NSTableView), CoreGraphics (PDF export), Swift Charts, Sparkle, ScreenCaptureKit, CryptoKit / CommonCrypto, Java (Jackcess) for the Money file converter, XcodeGen, XCTest |

## Why it exists

Microsoft Money was discontinued years ago and only runs on Windows. MacMoney reads the .mny file directly, read-only, and brings in accounts, categories, payees, transactions, splits, transfers, flags and recurring bills. Importing again is safe, so Money and MacMoney can run side by side until the switch is final.

From there it is a full personal-finance app. Bank and card downloads go in without ever adding a transaction twice. Registers reconcile against statements. A forecast projects balances from bills and deposits, and what-if scenarios show what a decision would do before it is made. One or more sole-proprietor businesses can be tracked through their own accounts or tagged inside personal ones, producing a draft Schedule C.

Everything stays on the Mac. Financial data never leaves your computer (the only optional network check is Sparkle reading `appcast.xml` for app updates), the data is a standard SQLite file, and backups are verified, Mac-labeled, and can be encrypted.

## In numbers

| | |
|---|---|
| Swift in the app | about 23,100 lines |
| Unit tests | 128 |
| Data models | 21 |
| Network connections | 0 (except optional Sparkle update checks) |
| Register rows shown without lag | 10,000+ |

## Features

### Import from Microsoft Money

Reads .mny files from Money 2005 through Sunset Edition, including password-protected ones, without modifying them.

- Accounts, categories, payees, transactions, splits, transfers, flags and recurring bills
- Re-import as often as you like: Money's records update in place and everything added in MacMoney is kept
- The import summary compares every account's balance with what Money stored, to the cent
- A backup is taken before every import

### Bank and card downloads

CSV, Excel and OFX/QFX from Bank of America, Chase, American Express, Discover and most other banks.

- Drop a file or a whole folder; each file finds its account from what the app learned last time
- Nothing is ever added twice, even from overlapping files
- Payments already entered by hand are matched instead of duplicated
- Edits are kept and deleted rows stay deleted on re-import
- Payee names are tidied; the bank's original text is kept and searchable
- Optional balance check, import history, and undo for every import

### Registers

One register per account, built to feel like Money's—with bulk tax-prep tools.

- Running balance, cleared and reconciled status, voids, transfers and splits
- Flags with a note and an action date
- Balance Account reconciles against a statement and beeps at zero; sessions can be postponed
- Full multiselect (Shift/⌘-click, ⌘A) with a bulk action bar and keyboard shortcuts (B business, P personal, T tags) to classify and tag dozens of rows at once, with full ⌘Z undo
- Filters by status (Unreconciled, Flagged, Upcoming), Business/Personal/Unreviewed/Missing Schedule C line, tax year or custom range, and custom tags—plus CSV export of any filtered view
- Double-click a cell to edit that field; Return saves; undo and redo for register changes
- Double-click a date to go straight to the day
- Bank, credit card, loan and investment accounts, with Set Balance and drag-to-order

### Purchases

What was bought, item by item, linked to the charge that paid for it.

- Import Amazon orders from Amazon's own export or Amazon Order Extractor. Nothing is added twice, saved invoices become receipts, and orders link to their card charges.
- Itemize any charge by hand, from any store
- Assign individual items in the same order to different businesses or personal, with Schedule C line, business-use %, purpose, and custom tags
- Reviewed business purchase items roll straight into Schedule C and Profit & Loss using the linked charge date without double-counting the card charge
- Notes, web links and receipt files (referenced where they are, never copied)

### Tags & Tag Management

Cross-cutting colored tags for both purchase items and register transactions.

- Right-click one or more tagged rows to set Business, Schedule C line or Category, with one ⌘Z for the whole selection
- Dedicated **Tags** page with a sortable **All Tags** overview table and **By Tag** explorer
- Create, rename, recolor, annotate, merge, and delete tags; add or create tags inline while reviewing items
- Multi-tag filtering (Match Any / Match All / Untagged) and sortable tag pill columns across Registers, Purchases, Find, Payees, Schedule C, and Profit & Loss
- Deduplicated totals when both a linked register charge and its itemized purchase items share a tag

### Find, Payees and Deposit Sources

Search everything, see where money goes and comes from, and bulk-tag results directly.

- Find across every account, open or closed, with Business/Review and multi-tag filters plus CSV export
- Per-payee trend chart, totals by year and by category, every transaction, bulk Business/Tag actions, and CSV export
- Saved Payee Rules (exact or contains) that auto-apply on bank import and on demand across unreviewed transactions without overwriting reviewed items
- Select several payees at once; save selections and filters as presets
- Back and forward navigation between reports

### Bills & Deposits

Recurring items that keep their day of the month.

- Weekly, every other week, twice a month, monthly, quarterly, yearly and more
- Enter, skip, or pre-load everything due into the right registers
- Transfer bills post to both accounts
- Optional auto-pay flag on entered items
- Return enters a bill, Esc cancels, and the next one is selected automatically

### Forecast and what-if scenarios

A balance projection that never double counts, plus named scenarios laid over it.

- Today's balance + entries made ahead + bills not yet entered
- 3 to 36 months or a custom range, for one account or all bank accounts
- Hover the chart to see what moves the balance each day
- Scenarios: one-time or recurring amounts, changed or stopped bills, drawn against the baseline with the difference shown

### Business, Schedule C & Tax Prep

Bookkeeping and accountant handoff for one or more sole-proprietor businesses.

- Support multiple active businesses simultaneously (plus Inactive/Archived status to keep past reports without cluttering pickers)
- Link whole accounts to a business, tag individual transactions in mixed personal accounts, or assign itemized purchase items per business
- Map categories to Schedule C lines once; track business-use percentages, 50% meals, vehicles & mileage, the home office (both IRS methods, line 30), and depreciable assets (line 13)
- **Tax Prep** hub: per-account review progress bars with one-click jump to unreviewed register rows, a **Schedule C Pre-Flight Audit** (missing lines, unreviewed items, $2,500+ capitalization check, meals/travel purpose reminders, duplicates, unlinked purchases), a **Category & Line Matrix**, and a **Payee Rules** manager
- **Accountant Export Package**: multi-CSV folder (Schedule C, Profit & Loss, unified transaction & purchase detail with tags and receipt filenames, vehicles, assets, plus optional separate NY / State tax-tagged items) and a printable US-Letter PDF summary
- Import drives from MileIQ, with a preview, updates instead of duplicates on re-import, and the IRS rate for each date
- Import an existing depreciation schedule from CSV, with a preview, a line 13 check, and estimates marked until filed

### Backup, restore and data checks

Built so the data file can be trusted — even when sharing a backup folder across multiple Macs.

- Verified point-in-time backups, manual or automatic on quit (flushing pending edits before snapshotting)
- Optional AES-256 encryption and shared iCloud Drive folder with per-Mac labeling (`[Mac Name]` in filenames and a **Mac** column in Backups)
- Per-Mac automatic retention pruning so quitting or updating on a second Mac never prunes the primary Mac's backups
- A safety backup before every import and every restore (without writing a duplicate automatic copy during restore relaunches)
- Check Data File looks for database damage and bookkeeping inconsistencies
- Backups made by older versions restore into newer ones, checked by a test

## Technical highlights

**Reading a format with no specification.** A Money file is an encrypted Jet database with an undocumented schema. A small bundled Java converter (built on Jackcess) opens a copy read-only and writes JSON; the app decodes that and merges it. The schema notes worked out along the way are published in the repository.

**Re-import that is always safe.** Every record from Money carries its Money id, and the importer writes only Money-owned fields. App-owned fields (business tags, tax lines, notes, presets) live separately, so importing the same file a hundred times changes nothing and loses nothing.

**Bank imports that never duplicate.** Each bank row gets a fingerprint (the bank's reference, or date + amount + normalized description, with an occurrence number so two identical same-day charges stay two). Fingerprints are remembered even after the transaction is edited or deleted. Rows that match something already in the register within a week are linked rather than added.

**Exact money, stable dates.** Amounts are integer cents everywhere; there is no floating point where money is added up. Dates are calendar days stored at noon UTC, so a transaction never changes day when the time zone does.

**Fast with decades of history.** Views never walk the SwiftData relationship graph. A ledger index keeps plain value rows, built once at launch (about 0.6 s for 8,000 entries) and patched from save notifications (about 40 ms). Large lists use a custom NSTableView wrapper with fixed row heights instead of SwiftUI's Table, which froze for seconds on 7,500 rows; it shows them in about 5 ms.

**Backups you can rely on — across one Mac or several.** Backups use SQLite's online backup API (after explicitly flushing pending SwiftData edits), so they are consistent while the app is running, and each one is integrity-checked after it is written. Encrypted backups use PBKDF2-HMAC-SHA256 and AES-256-GCM in authenticated 1 MB chunks. When multiple Macs share an iCloud Drive backup folder, each backup embeds its Mac's name in the filename and UI and automatic retention (`keep N`) is pruned per Mac so a second computer can never overwrite or prune the primary Mac's history. Restores are staged and applied before the store is opened, skipping quit-time auto-backups in favor of a single `(Before restore)` safety copy.

**Private by construction.** Financial data never leaves your Mac (only optional Sparkle update checks hit GitHub's `appcast.xml`). Receipts are referenced by bookmark, not copied. The data is a standard SQLite file in Application Support that the owner can open with any tool.

**Ready for iCloud sync.** All 21 models follow CloudKit's rules from the start (defaults or optionals on every attribute, optional relationships, no unique constraints), with identity carried by a uuid. New tables and optional fields migrate automatically so older `.macmoneybackup` files restore cleanly into newer versions.

**Screenshots without real data.** A built-in demo mode generates five years of an invented household from a seeded generator. The app photographs its own window screen by screen, and every picture is read back with OCR and rejected if the developer's name or home folder appears in it. The pictures on this page were made that way.

## Screenshots

### Registers

**Account register.** A checking register with running balance, cleared and reconciled marks, flags with notes, transfers, and the transaction form underneath. A briefcase marks transactions that count toward a business.

![MacMoney checking account register with a transaction selected and its details in the form below](../screenshots/register-checking.png)

**Credit card register.** Card charges brought in from a bank download, with payee names tidied up and Amazon charges showing the items that were bought.

![Credit card register listing recent charges with categories and linked purchase items](../screenshots/register-credit-card.png)

**Multiselect bulk actions and tags.** Select multiple rows across a checking or credit card register to bulk-assign Business/Personal, Schedule C lines, business-use %, categories, tags, or cleared status — with single-step ⌘Z undo.

![Studio Visa register with four transactions selected, colored tag pills, Business and Schedule C Line columns, and the floating bulk action bar at the bottom](../screenshots/register-bulk-tags.png)

**Loan register.** An auto loan paying down: each month's interest charge and the payment transferred from checking.

![Auto loan register showing monthly interest and payments](../screenshots/register-auto-loan.png)

**Balance Account.** Reconciling against a statement. Tick off what cleared; the difference counts down and the app beeps when it reaches zero.

![Balance Account sheet with cleared transactions ticked and the remaining difference shown](../screenshots/balance-account.png)

### Bank and card downloads

**Import bank files.** Drop a folder of downloads. Each file is matched to its account, and shows how many rows are new, already in the register (matched) or already imported.

![Import Bank Files sheet listing four downloads with new, matched and already imported counts](../screenshots/bank-import.png)

**Import history and undo.** Every import is recorded with what it added and matched, and can be undone.

![Import history listing two past imports with Undo buttons](../screenshots/bank-import-history.png)

### Purchases

**Purchases to review.** Item-level purchases from an Amazon order export. Press B or P to mark an item business or personal.

![Purchases list showing unreviewed Amazon items](../screenshots/purchases-review.png)

**Itemized purchase with business assignment and tags.** A camera bought for the business, itemized from the card charge: pick any active business directly on the items, set a Schedule C line, business-use %, purpose, and attach multiple colored tags inline.

![Purchases view with three camera items selected showing the multi-business picker, Schedule C line, and inline colored tag pills in the side panel](../screenshots/purchases-itemized.png)

### Tags

**Tags overview and management.** Every custom tag in one sortable table: colored badges, notes, separate purchase and register transaction counts, deduplicated item counts, and net totals — with create, edit, merge, and delete.

![Tags overview table listing seven color-coded tags with purchase counts, transaction counts, deduplicated item totals, and net amounts](../screenshots/tags-overview.png)

**By Tag explorer with deduplicated totals.** Inspect every purchase item and register transaction carrying a tag, edit its color and notes inline, filter by period or business, and see linked charges deduplicated automatically from the total.

![By Tag view for the Equipment tag showing 39 mixed purchase items and register transactions with purple Equipment and red State Sales Tax pills and deduplicated total](../screenshots/tags-by-tag.png)

### Find and reports

**Find Transactions.** One search across every account, open or closed, with the match count and net total.

![Find Transactions results across several accounts](../screenshots/find-transactions.png)

**Payees overview.** Where the money went: totals, a monthly average, the top payees and their share.

![Payees overview with a stacked bar chart by year and a ranked list of payees](../screenshots/payees-overview.png)

**Payee report from a saved preset.** Four utilities selected with one click from a saved preset: a chart over time, totals by year and every transaction, ready to export.

![Payee report for four utility companies with chart and yearly totals](../screenshots/payees-report.png)

**Deposit Sources.** The same report for money coming in, here for the freelance business's clients.

![Deposit Sources report for five clients with yearly totals](../screenshots/deposit-sources.png)

### Planning

**Bills & Deposits.** Recurring bills, deposits and transfers with their next due dates. One is overdue; the car payment's schedule is open on the right.

![Bills and Deposits list with one bill selected and its schedule in the inspector](../screenshots/bills-and-deposits.png)

**Forecast.** Twelve months of projected balance from today's balance, entries already made ahead of time and bills not yet entered, with no double counting.

![Forecast chart of account balances over the next twelve months with the list of upcoming events](../screenshots/forecast.png)

**What-if scenario.** A new roof laid over the baseline forecast: the purple line is the scenario, the dashed line is what would have happened, and the summary shows the difference.

![Forecast chart with a what-if scenario line dipping below the dashed baseline](../screenshots/forecast-what-if.png)

**Scenario editor.** A scenario is a named set of changes: stop a deposit, change a bill, add a one-time or recurring amount. Nothing in the registers changes.

![Scenario editor listing three scenarios and the changes in one of them](../screenshots/scenarios.png)

### Business and Schedule C

**Schedule C.** A draft Schedule C for a sole-proprietor business — rolling up linked accounts, tagged register entries, and itemized purchases without double counting — with tag filters, a live Audit Clear badge, and one-click Accountant Package export.

![Schedule C report with income, expense lines, net profit, vehicle mileage, Audit Clear badge, and Accountant Package button](../screenshots/schedule-c.png)

**Profit & Loss.** Income and expenses by category for the year, with a month-by-month chart.

![Profit and loss report with category totals and a monthly bar chart](../screenshots/profit-and-loss.png)

**Business Purchases tab.** Every itemized purchase assigned to a specific business in one place, with period and tag filters — rolling directly into that business's Schedule C using the linked charge date.

![Business Purchases tab for Juniper Lane Studio listing 79 itemized business purchases with totals and quick B/P/T tagging footer](../screenshots/business-purchases.png)

**Tag Transactions.** For business activity that runs through personal accounts: filter, select and tag transactions with a business, a tax line and a business-use percentage.

![Tag Transactions table with business and tax line columns](../screenshots/tag-transactions.png)

**Home Office.** Business use of the home, with both IRS methods side by side and the bills behind them.

![Square feet of a studio and garage storage, the simplified and regular deductions, and a list of home bills](../screenshots/home-office.png)

**Vehicles & Mileage.** A vehicle's costs and trips in one list, with the standard mileage rate or actual expenses.

![One list of a vehicle's parking costs and business trips, with miles, amounts and totals](../screenshots/vehicles-and-mileage.png)

**Assets and depreciation.** Equipment the business depreciates over several years, with each year's amount entered from the accountant's schedule. The year's total goes on Schedule C line 13.

![Assets tab listing four business assets with cost, depreciation and remaining value, and one asset's yearly amounts](../screenshots/assets.png)

**Tax Line Setup.** Map each category to a Schedule C line once; it applies to every year and every business.

![Tax Line Setup listing categories and their Schedule C lines](../screenshots/tax-line-setup.png)

**All Businesses.** Gross income, expenses and net profit side by side when there is more than one business.

![All Businesses summary table for two businesses](../screenshots/all-businesses.png)

**Tax Prep — Review Progress.** Per-account checking and credit card review progress bars for the tax year, with one-click buttons to jump straight into each account's unreviewed rows and export an Accountant Package.

![Tax Prep Review Progress tab showing completion bars for every account and blue Review Unreviewed jump buttons](../screenshots/tax-prep-progress.png)

**Tax Prep — Schedule C Pre-Flight Audit.** Checks every business and mixed account for IRS accuracy gaps before filing: unreviewed entries, missing Schedule C lines, $2,500+ capitalization candidates, meals/travel missing business purpose, possible duplicates, and unlinked purchases.

![Tax Prep Pre-Flight Audit tab flagging unreviewed mixed-account transactions and meals or travel entries missing a business purpose](../screenshots/tax-prep-audit.png)

**Tax Prep — Saved Payee Rules.** Exact or contains rules that automatically classify recurring vendors (business/personal, business-use %, Schedule C line, and custom tags) on bank import or on demand across unreviewed rows.

![Tax Prep Payee Rules tab listing six saved rules with exact or contains badges, business percentages, Schedule C lines, and tags](../screenshots/tax-prep-rules.png)

### Safety

**Backups.** Verified point-in-time backups, manual or automatic on quit, optionally encrypted — with per-Mac labels and per-Mac retention pruning for shared iCloud Drive folders.

![Backups sheet listing multi-Mac backups with Date, Mac, Type, and Size columns alongside Back Up Now and Restore buttons](../screenshots/backups.png)

**Check Data File.** Looks for database damage and bookkeeping inconsistencies: broken transfers, splits that don't add up, duplicates.

![Check Data File sheet reporting no problems found](../screenshots/check-data-file.png)

### Getting started

**Welcome.** First launch: import a Microsoft Money file, or restore a backup when moving to a new Mac.

![Welcome screen offering to import from Microsoft Money or restore from a backup](../screenshots/welcome.png)

## Roadmap

1. Purchase rules: vendor and department defaults so newly imported Amazon orders arrive pre-classified
2. Card payment linking: pair credit card payments automatically with the checking transfers that paid them
3. Attachments on any register transaction and whole-order hiding in Purchases
4. Optional iCloud sync across Macs
