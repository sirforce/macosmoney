# Changelog

All notable changes to MacMoney are documented here. User-facing release notes for the in-app Sparkle updater and GitHub releases also live in [docs/release-notes.md](docs/release-notes.md).

## [0.19.0] - 2026-12-23

### Added
- **Home Office tab (`HomeOffice.swift`, `HomeOfficeView.swift`):** business use of the home for each tax year. Enter the home and business square feet, including part of a garage that isn't in the home's total, and choose the tag on the home's bills. The simplified method and Form 8829 are figured side by side with the profit limit, last year's carryovers and what carries forward. The method you choose goes on line 30.
- The home office appears on **Schedule C**, in **Profit & Loss**, the **Pre-Flight Audit** and the **Accountant Package** (`07-Home-Office.csv`). Bills already counted on another line are listed and left out.
- **Home Office guide** in the app, the Help menu and `docs/home-office.md`.

### Changed
- **Schedule C totals follow the form:** line 28 no longer includes the home office, and lines 29 and 30 are shown before line 31. Net profit is the same.
- A business's tabs are in the page instead of the toolbar, which hid them all when they didn't fit. In a narrow window they become a menu.

### Fixed
- **Lists that fit their columns (`FastTable`):** after a window got narrower, the scroll bar could cover the amounts, with a sideways scroll bar nothing needed.

### Tests
- Form 8829 limits and carryovers, the simplified cap, garages, bill types, tagged bills reaching line 30 once, and home office details in a restored backup.

## [0.18.1] - 2026-12-23

### Changed
- **Longer backup history (`Backup.prune`):** besides the newest automatic backups, the last one of each of the 14 most recent days and 12 most recent months is kept. Before, quitting often in one day pushed out everything older.

### Tests
- Every kind of record is compared row by row after an encrypted backup and restore. A new kind of record fails the test until it's covered.

## [0.18.0] - 2026-12-23

### Added
- **Vehicle activity list (`VehicleActivity.swift`):** **Vehicles & Mileage** shows a vehicle's transactions and trips together, for one year or all years, with a note on any cost Schedule C doesn't count. **No Vehicle** lists car and truck expenses with no vehicle, ready to assign. Open a transaction in its register, change its type of cost, remove it from the vehicle, or export the list as CSV.
- **Register view, Unreconciled + last 30 days:** everything not reconciled yet, plus all activity from the past 30 days, reconciled or not.

## [0.17.1] - 2026-12-23

### Fixed
- **Column widths (`FastTable.fitsWidth`):** the lists in **Assets** and **Vehicles & Mileage** fit their columns again when the window changes size. Names shorten before amounts do, so amounts of $10,000 or more in **Assets** are no longer cut off.

## [0.17.0] - 2026-12-22

### Added
- **Create an asset from purchases (`CreateAssetSheet.swift`, `AssetPurchases.swift`):** from **Schedule C**, **Assets**, or by right-clicking transactions in a register or Tag Transactions. Several payments can make one asset, and purchases can be linked to one already in the list (`Asset.sourceUUIDs`). Costs on an expense line move to Equipment / asset purchase, so they aren't deducted twice.
- **First-year estimates:** 5-year or 7-year MACRS (half-year) or Section 179, marked as an estimate, with a note when mid-quarter rates may apply.
- **Missing asset reminders** on **Schedule C**, **Assets** and in the **Pre-Flight Audit**. A listed asset with the same cost and a date close to the purchase counts as a likely match.

### Fixed
- The **Remaining** column in **Assets** is no longer cut off in smaller windows.

## [0.16.0] - 2026-12-22

### Added
- **Payee rules can assign a vehicle and type of cost (`PayeeRule.vehicleUUID`, `vehicleExpenseRaw`).** They fill in unreviewed transactions, and those already in the vehicle's business with no vehicle or tax line. They skip costs from before the vehicle was placed in service, pause while it's inactive, and turn off if it's deleted. Saving a rule from a transaction, and applying one to the same payee, now carry its vehicle too.
- **Vehicle reminders:** the year's assigned costs in **Vehicles & Mileage**, and a warning there, on **Schedule C** and in the **Pre-Flight Audit** when a vehicle's miles and costs don't add up to a deduction.
- **In-app help:** a vehicle guide (`VehicleGuide.swift`), tips on the vehicle, mileage, payee rule and asset fields, and a **Help** menu that opens the guides.
- New guide, [Vehicle Costs and Mileage](docs/vehicle-costs.md).

## [0.15.1] - 2026-12-22

### Added
- **Delete a vehicle (`Vehicle.delete(from:)`, `VehiclesView`):** from the trash button, the right-click menu or ⌫. It says which trips and transactions are attached, backs up first when there are any, and keeps assigned transactions in the business. The right-click menu also marks a vehicle inactive or active.

### Fixed
- Undoing an older transaction edit is safe after its vehicle has been deleted.

## [0.15.0] - 2026-12-22

### Added
- **MileIQ import (`MileageImport.swift`, `MileageImportSheet.swift`):** bring drives into **Vehicles & Mileage** from a MileIQ CSV report, with a vehicle for each name, a preview and a backup first. Drives are matched by start and end time, so importing a corrected report updates them; drives no longer in the report can be removed.
- Trips keep where they began and ended (`startPlace`, `endPlace`), shown as **From** and **To**.
- **Mid-year mileage rates (`MileageRates`):** a year can have a second rate from July 1. Built-in rates now cover 2015 through 2026, including both rates for 2022 and 2026.
- New guide, [Importing Mileage from MileIQ](docs/importing-mileage.md).

### Changed
- The trip list sorts by any column, and several trips can be deleted at once, after confirming.

### Fixed
- Business miles from July 2026 on use the IRS rate of 76¢ instead of the January rate.

## [0.14.3] - 2026-12-22

### Changed
- **Assets layout (`AssetsView.swift`):** the list now fills the window and uses `FastTable`, with sortable columns, a **Method** column, search, a filter (In Use, Retired, Over Cost) and totals for the business at the top. Retired assets are dimmed, estimates carry an asterisk, and the empty states say what to do next.
- `MACMONEY_TOUR_SIZE` sets the demo window size for checking layouts.

### Fixed
- **Assets** and **Vehicles & Mileage** collapsed to a short strip in the middle of the window.
- The open asset form reloads after an import instead of closing.
- `FastTable.fitsWidth`: column widths saved in a wide window no longer push the asset amounts off screen in a smaller one.

## [0.14.2] - 2026-12-22

### Added
- **Asset import (`AssetImport.swift`, `AssetImportSheet.swift`):** bring a business's depreciation schedule into **Assets** from a CSV, with a template, a preview, a line 13 check and a backup first. Importing again updates the same assets.
- **Estimated depreciation:** a year's amount can be marked **Estimate**; line 13 details label it.
- **Pre-Flight Audit:** flags depreciation still marked as an estimate, and assets depreciated beyond their cost.
- New guide, [Importing Assets and Depreciation](docs/importing-assets.md), including notes for AI agents.

## [0.14.1] - 2026-12-22

### Added
- **Assign from the Tags page (`TagsView.swift`, `TaggedBulkEdit.swift`):** right-click one or more rows in **Tags ▸ By Tag** to set **Business**, **Schedule C Line** or **Category** (category on register transactions only), with one `⌘Z` for the whole selection, plus a new **Line** column.

## [0.14.0] - 2026-12-22

### Added
- **Amazon Order Extractor Import & Cross-Format Deduplication (`AmazonExport.swift`, `PurchaseImporter.swift`, `PurchasesView.swift`):**
  - Auto-detects both Amazon's official "Request Your Data" (`Your Orders`) export and Amazon Order Extractor outputs (`orders.json`, or `orders.csv`/`items.csv` fallback, or the output directory) in **Import Amazon Orders…**, window drag-and-drop, and `BankImportView` without misrouting companion files (`report.html`, `invoices/*`) or double-reading nested subdirectories.
  - Added bidirectional Order ID deduplication (`amazon-extractor:<orderID>` vs. `amazon:<orderID>|<shipDate>`) so overlapping orders—including split-shipment orders—are never duplicated in either import order while preserving existing tags, purposes, notes, refunds, and charge links, and keeping multi-shipment official re-imports working as before.
  - Proportionally allocates order-level tax, shipping, and discounts across line items using exact integer largest-remainder math so item amounts sum to the order grand total for accurate business reporting and credit card auto-linking.
  - Parses card last-4, gift card usage, and card charge dates from extractor payment strings, and skips cancelled and `$0` orders as well as CSV `TOTAL` rows.
  - Automatically attaches local PDF invoices (falling back to HTML) as `PurchaseFile` receipt references on both newly imported orders and matching already-imported orders without duplicating attachments, and reports attached invoice counts in the import summary.
  - Added synthetic unit tests and an optional env-var-gated cross-format real-data test (`TEST_RUNNER_MACMONEY_AMAZON_FOLDER` + `TEST_RUNNER_MACMONEY_AMAZON_EXTRACTOR_FOLDER`) in `PurchaseTests.swift`.

## [0.13.3] - 2026-12-21

### Fixed
- **Register Double-Click Date Editing (`EntryFormView.swift`):**
  - Replaced SwiftUI's `DatePicker` on the register transaction form with `DayDatePicker` (`NSViewRepresentable` wrapping `DayFocusNSDatePicker`) so double-clicking a **Date** cell in Register view reliably focuses the date control and highlights the **calendar day** subfield rather than starting on month or leaving the control unfocused.
  - Automatically adapts to the user's locale short-date component order (`M/d/y`, `d/M/y`, `y-M-d`, etc.), resets any previously active subfield (such as year) back to day on double-click, and commits or discards buffered single-digit day entries cleanly on **Return**, **Save**, or **Cancel**.

## [0.13.2] - 2026-12-21

### Fixed
- **Faster Bills & Deposits Register Entry (`BillsView.swift`):**
  - Updated `EnterBillSheet` so initial focus goes to **Amount** instead of the date picker, ensuring pressing **Return** or keypad **Enter** immediately submits the entry (matching the **Enter** button) instead of popping open the calendar, and guarded against double submission.
  - Wired **Esc** (`.onExitCommand` + `.cancelAction`) to cancel and close the entry modal without adding a transaction.
  - Automatically selects the next active bill at the top (or the next bill at the same list slot when working further down) after entering or skipping a bill from the modal so consecutive bills and deposits can be entered efficiently.

## [0.13.1] - 2026-12-09

### Fixed
- **Multi-Mac Backup Identification & Per-Mac Pruning (`Backup.swift`, `BackupViews.swift`):**
  - Embedded the sanitized Mac name into new backup filenames (e.g. `MacMoney 2026-12-09 003500 [MacBook Pro] (Automatic).macmoneybackup`) while remaining 100% backward-compatible with older unlabelled backups.
  - Added a **Mac** column to **File ▸ Backups…** (highlighting backups from other Macs vs. `This Mac`) and source Mac / size details in **Restore Backup** so backups in a shared iCloud Drive folder cannot be confused across computers.
  - Scoped automatic backup pruning (`keep N`) per Mac so quitting or updating on a second Mac never prunes away your primary Mac's automatic backups.
- **No Redundant Automatic Backup During Restore (`Backup.swift`):**
  - Skipped `Backup.makeAutomaticIfDue()` on quit when a restore is already staged, preventing an extra `(Automatic)` backup from being written one second before `(Before restore)`.
- **Flush Unsaved Edits on Quit (`MacMoneyApp.swift`):**
  - Explicitly saves `ModelContext` in `applicationWillTerminate` before taking the quit-time automatic backup so any pending edits in memory are guaranteed to be on disk first.
- **Release Packaging (`tools/release/release.sh`):**
  - Switched DMG creation to a `-nobrowse` writable APFS image with `-force` detach fallback before UDZO conversion to avoid macOS `Resource busy` unmount errors when CoreSimulator or Spotlight touches new mounts.

## [0.13.0] - 2026-12-08

### Added
- **Global Tags & Tag Management (`TagsView`, `TagModels`, `TagComponents`)**
  - CloudKit- and backup-safe `Tag` model (`uuid`, `name`, `colorName`, `notes`, `created`) with multi-tag references on both `Entry` and `PurchaseItem` (full `⌘Z` undo/redo on register entries).
  - Dedicated **Tags** sidebar page with **All Tags** sortable overview table and **By Tag** explorer, sidebar sorting (Name, Usage, Color, Newest), inline & modal tag editing, tag merging, tag deletion, and bulk add/create/remove tag actions on items with deduplicated totals across linked purchases and charges.
  - Colored tag pill badges and alphabetical tag sorting (untagged last) in `FastTable` across Purchases, Account Registers, Find Transactions, Payees, and Tag Transactions.
  - Reusable `TagTokenEditor`, `QuickTagPopover` (`T` shortcut), `NewTagSheet`, `TagFilterButton` (Match Any / Match All / Untagged), and right-click `Tags ▸` checkmarked submenus everywhere.
- **Multi-Business Purchases & Accounting Roll-Up**
  - Direct multi-business assignment (`PurchaseItem.Assignment`) in `PurchaseDetail`, `PurchaseEditor`, Purchases footer menu, and right-click menus—allowing items in the same order to belong to different businesses or personal.
  - Active / Inactive (`isArchived`) status on `Business` to hide archived businesses from assignment pickers while preserving historical reports and sidebar access.
  - Business-scoped **Purchases** tab inside `BusinessView` and per-business filtering in **All Purchases**.
  - `ScheduleCReport` and `ProfitLossView` roll-up of non-returned business `PurchaseItem`s using the **linked charge date** (falling back to `purchase.chargeDate`), automatically replacing reviewed linked register charges to prevent double-counting, surfacing missing-line and unreviewed-purchase warnings, supporting tag filters, and including `Tags` and receipt filenames in exports.
- **Checking & Credit Card Register Multiselect, Bulk Editing, & Filters**
  - Full multiselect (`Shift`/`⌘`-click, `⌘A`) in `RegisterView` with `BulkEntryActionBar` (Business, Personal, Schedule C Line, Business %, Tags, Category, Status, Account Default, Apply to Unreviewed Payee, Save Payee Rule, Delete) backed by batch `EntryUndo`.
  - Keyboard shortcuts (`B`, `P`, `T`) with `QuickBusinessPopover` when multiple active businesses exist.
  - Business/Review status filter (`All`, `Unreviewed`, `Business (any)`, per-business, `Personal`, `Missing Schedule C line`), specific Tax Year and Custom Date Range filters, visible `Business` and `Line` columns, filtered/selected subtotals, and filtered register CSV export.
  - Matching bulk action bars, Business/Line/Tags columns, right-click menus, and CSV exports in `FindView` and `PayeesView`.
- **Saved Payee Rules (`PayeeRule`, `PayeeRuleEngine`)**
  - Exact or substring payee rules that auto-apply on bank import (`BankImporter`) and on demand across unreviewed entries without overwriting already-reviewed transactions.
- **Tax Prep Hub & Accountant Export Package (`TaxPrep`, `TaxPrepView`, `AccountantExporter`)**
  - New **Tax Prep** sidebar page under Business (plus a live Audit badge and Accountant Package button in `ScheduleCView`):
    - **Review Progress** per checking/credit card account with one-click jump into that register filtered to unreviewed items.
    - **Pre-Flight Audit** flagging missing Schedule C lines, unreviewed mixed-account entries, unreviewed linked purchases, ≥$2,500 capitalization candidates, meals/travel missing purpose/memo, possible duplicate entries, unlinked business purchases, and transfers with explicit tax lines.
    - **Category & Line Matrix** across checking, credit cards, and itemized purchases.
    - **Payee Rules** manager.
  - One-click **NY / State Tax** starter tags (`StateTaxTags`) and **Accountant Export Package** generating multi-CSV folders (`01-Schedule-C.csv`, `02-Profit-and-Loss.csv`, `03-Transactions-and-Purchases-Detail.csv`, `04-Vehicles-and-Mileage.csv`, `05-Assets-and-Depreciation.csv`, `06-State-Tax-Items.csv`) plus a paginated printable US-Letter PDF summary (`00-Accountant-Summary.pdf`).
- **Backup & Legacy Compatibility Tests**
  - Expanded `BackupTests` and added `TagAndMultiBusinessTests` and `TaxPrepTests` (77 unit tests total), including restoring genuine pre-`Tag` / pre-`PayeeRule` / pre-`isArchived` `.macmoneybackup` files.

### Fixed
- Fixed multi-business assignment bug in Purchases where only the first/default business could be selected or reassigned in `PurchaseDetail`, `PurchaseEditor`, and context menus.
- Fixed **Needs review** filter in `PurchasesView` so items marked Personal or Business inside multi-item orders leave the **Needs review** queue immediately, and ensured live refresh of Purchases and sidebar badges via `LedgerIndex`.
- Fixed `TagFlowLayout` width sizing inside grouped macOS forms and bumped `FastTable` autosave keys so newly added `Business`, `Line`, and `Tags` columns appear immediately.

## [0.12.1] - 2026-12-05

- Automatic updates with Sparkle (`appcast.xml` + EdDSA signing).
- Fixed `Status` label wrapping in the transaction form.
- Isolated test host store, fixed `LedgerIndex` Swift concurrency warnings, and resolved `Forecast.swift` type-checker timeout.

## [0.12] - 2026-12-05

- First automatic update delivered via Sparkle; isolated unit test host store.

## [0.11.1] - 2026-12-05

- Added Sparkle automatic updates and fixed transaction form `Status` label wrapping.

## [0.11] - 2026-11-25

- Added `--demo` mode with deterministic sample household data, per-business Assets & Depreciation (Schedule C line 13), and automated screenshot pipeline.

## [0.10] - 2026-10-30

- Added Bank & Card Downloads (CSV/XLSX/OFX/QFX/QBO), itemized Purchases & Amazon export import, Set Balance, All-Accounts Search, reorderable sidebar accounts, inline register double-click editing, and Undo/Redo (`⌘Z`/`⇧⌘Z`).
