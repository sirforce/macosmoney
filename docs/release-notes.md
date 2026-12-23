# Release Notes

Newest first. `tools/release/publish.sh` copies a version's section into its GitHub release and into the update window MacMoney shows, so write each entry for someone using the app.

## 0.19.0

- **Home Office:** Each business has a new **Home Office** tab. Enter the square feet of your home and of each space used only for the business, and choose the tag you use for the home's bills. MacMoney compares the simplified method with the regular method (Form 8829), including the profit limit and amounts carried forward. The method you choose goes on Schedule C line 30.
- **Part of a Garage:** Using half the garage? Enter that area and the size of the whole garage, and the business share is figured fairly.
- **For Your Accountant:** The Accountant Package now includes a home office worksheet with both methods and every bill. **About Home Office** explains what counts and what to leave out.
- **Schedule C Totals Match the Form:** Line 28 no longer includes the home office, and lines 29 and 30 are shown. Net profit is the same.
- **Business Tabs Stay Visible:** The tabs moved from the toolbar into the page. In a narrow window they become a menu.
- **Amounts No Longer Covered:** After making a window narrower, a scroll bar could cover the amounts in **Assets** and **Vehicles & Mileage**.

## 0.18.1

- **Longer Backup History:** MacMoney now also keeps the last automatic backup from each of the 14 most recent days and 12 most recent months. Before, opening and quitting often in one day could push out all the older ones. Manual backups are still never deleted.

## 0.18.0

- **Everything for a Vehicle in One List:** **Vehicles & Mileage** now shows a vehicle's transactions and trips together, for one year or all years. Double-click a transaction to open it in its register, or right-click to change its type of cost or remove it from the vehicle. A note explains any cost that isn't counted on Schedule C.
- **Find Car Expenses With No Vehicle:** Choose **No Vehicle** to see car and truck expenses that aren't assigned yet, and right-click to assign them.
- **Export:** Save the vehicle list as a CSV file for a spreadsheet or your accountant.
- **New Register View:** **Unreconciled + last 30 days** shows everything not reconciled yet, plus all recent activity.

## 0.17.1

- **Amounts No Longer Cut Off in Assets:** Costs of $10,000 or more could be shortened, even in a large window. Columns in **Assets** and **Vehicles & Mileage** now adjust when the window changes size, and names shorten before amounts do.

## 0.17.0

- **Create Assets from Purchases:** Bought equipment for the business? Click **Create Assets…** on **Schedule C** or **Assets**, or right-click transactions and choose **Create Asset…**. MacMoney fills in the name, date and cost. Several payments, such as a deposit and its balance, can make one asset, and you can link a purchase to an asset that's already in your list.
- **Missing Asset Reminders:** **Schedule C**, **Assets** and the **Pre-Flight Audit** now list equipment purchases that aren't in Assets yet, so their depreciation isn't forgotten.
- **First-Year Estimates:** Choose 7-year, 5-year or Section 179 to estimate a new asset's first year on line 13. It's marked as an estimate until you enter the amount your accountant filed.
- **Not Deducted Twice:** When a purchase on an expense line becomes an asset, it moves off that line.
- **Assets Layout Fix:** The **Remaining** column is no longer cut off in smaller windows.

## 0.16.0

- **Payee Rules for Vehicles:** A payee rule can now assign a vehicle and type of cost, so your van's insurance company, for example, is always filed as the van's insurance. Choose the business in **Tax Prep ▸ Payee Rules**, then **Vehicle** and **Type of cost**. Rules never change choices you've made, and skip costs from before the vehicle was in service.
- **Vehicle Cost Reminders:** **Vehicles & Mileage** shows the costs assigned each year. MacMoney warns you when a vehicle has miles but no costs, costs but no miles, or costs that don't count with the standard mileage rate.
- **Help Where You Need It:** Point at vehicle, mileage, payee rule and asset fields for tips, or click **?** for a short guide to vehicle costs. The **Help** menu opens the full guides in your browser.
- **New Guide:** *Vehicle Costs and Mileage* covers fuel, insurance, repairs, registration and common mistakes.

## 0.15.1

- **Delete a Vehicle:** In **Vehicles & Mileage**, select a vehicle and click the trash button, or right-click it and choose **Delete Vehicle…**. MacMoney tells you which trips and transactions are attached, and backs up first if there are any. Transactions assigned to the vehicle stay with the business, but need a Schedule C line.
- **Mark Inactive from the List:** Right-click a vehicle to mark it inactive or active. Inactive vehicles are labeled in the list and keep their history.

## 0.15.0

- **Import Drives from MileIQ:** In a business's **Vehicles & Mileage** tab, choose **Import from MileIQ…** and pick a report saved as CSV. Choose which vehicle each one belongs to, and check the drives and mileage totals before anything is saved. MacMoney backs up first.
- **Import Again After Corrections:** Change drives in MileIQ, download the report again and import it. Drives already here are updated, not added twice, and you can remove ones you've since deleted or joined. Trips you typed in are never changed.
- **Two Mileage Rates in One Year:** The IRS raised the 2026 rate from 72.5¢ to 76¢ on July 1. Each trip now uses the rate for its date, so your 2026 mileage deduction may go up. **IRS Rates…** now includes 2015 through 2026.
- **Better Trip List:** Click a heading to sort, see where imported drives began and ended, and select several trips to delete together.
- **New Guide:** *Importing Mileage from MileIQ* covers getting the report ready, correcting drives and what to check with your accountant.

## 0.14.3

- **Better Assets Screen:** The asset list now fills the window. Click a column heading to sort, search by name, method or notes, or show only assets that are **In Use**, **Retired** or **Over Cost**. Totals at the top show line 13 for the year, total cost, how much has been depreciated and how much is left.
- **Easier to Read:** Retired assets are grayed out, estimates have an asterisk, amounts beyond an asset's cost are red, and a new **Method** column shows how each asset is depreciated.
- **Vehicles & Mileage Layout Fix:** The vehicle list and trip log now use the full height of the window too.

## 0.14.2

- **Import Assets from a Depreciation Schedule:** If a business already has equipment on a depreciation schedule, bring the whole list in at once. In the business's **Assets** tab, choose **Import ▸ Save CSV Template…**, fill it in, then **Import from CSV…**. A preview shows what's new, compares each year's total with line 13 on your return, and marks anything written off beyond its cost. MacMoney backs up first, and importing again updates the same assets instead of adding them twice.
- **Estimated Depreciation:** Tick **Estimate** beside a year's amount when it's a projection. Line 13 details label it until you enter the filed figure.
- **More Tax Prep Checks:** The Pre-Flight Audit now points out depreciation that is still an estimate, and assets depreciated by more than they cost.
- **New Guide:** *Importing Assets and Depreciation* covers finding the right report, filling in the file and common mistakes such as missing Section 179 amounts.

## 0.14.1

Everything released today, 0.14.0 and 0.14.1, in one place:

- **Assign Business, Schedule C Line and Category from Tags:** In **Tags ▸ By Tag**, select one or more rows and right-click to set their **Business**, **Schedule C Line** or **Category**. It works on register transactions and purchase items together, and **⌘Z** undoes the change for the whole selection. Category applies to register transactions only; splits, transfers and closed accounts are left alone.
- **Schedule C Line Column in Tags:** The By Tag list has a new **Line** column. An orange dash marks a business row that has no line yet.
- **Alternative Amazon Order Extractor Import:** **Import Amazon Orders…** (and window drag-and-drop) now automatically detects and imports exports from the Amazon Order Extractor (`orders.json`, or `orders.csv`/`items.csv` fallback, or the output folder) alongside Amazon's official "Request Your Data" (`Your Orders`) export.
- **Cross-Format Duplicate Prevention:** Orders are matched by Amazon Order ID in both directions—whether you import Amazon's official export first and the extractor later, or the extractor first and Amazon's official export later—so overlapping orders (including multi-shipment orders) are never duplicated and your existing business/personal tags, notes, and charge links stay untouched. Cancelled and `$0` orders are skipped automatically.
- **Accurate Item Totals & Automatic Invoice Receipts:** Order-level tax, shipping, and discounts from the extractor are allocated proportionally across items so totals match card charges for automatic linking. Local PDF invoices (falling back to HTML) downloaded by the extractor are automatically attached as receipt links on both newly imported and matching already-imported orders without duplicating attachments.

## 0.14.0

- **Alternative Amazon Order Extractor Import:** **Import Amazon Orders…** (and window drag-and-drop) now automatically detects and imports exports from the Amazon Order Extractor (`orders.json`, or `orders.csv`/`items.csv` fallback, or the output folder) alongside Amazon's official "Request Your Data" (`Your Orders`) export.
- **Cross-Format Duplicate Prevention:** Orders are matched by Amazon Order ID in both directions—whether you import Amazon's official export first and the extractor later, or the extractor first and Amazon's official export later—so overlapping orders (including multi-shipment orders) are never duplicated and your existing business/personal tags, notes, and charge links stay untouched. Cancelled and `$0` orders are skipped automatically.
- **Accurate Item Totals & Automatic Invoice Receipts:** Order-level tax, shipping, and discounts from the extractor are allocated proportionally across items so totals match card charges for automatic linking. Local PDF invoices (falling back to HTML) downloaded by the extractor are automatically attached as receipt links on both newly imported and matching already-imported orders without duplicating attachments.

## 0.13.3

- **Faster Date Editing in Account Registers:** Double-clicking a transaction's **Date** in the register now jumps straight into the date field with the **calendar day** highlighted and ready to edit, so you can type a new day or use the ↑/↓ keys without stepping past the month first (and still use ←/→ when you want to change the month or year).

## 0.13.2

- **Faster Keyboard Flow in Bills & Deposits:** Pressing **Return** or **Enter** in the "Enter in Register" modal now enters the bill immediately instead of opening the date picker calendar, and pressing **Esc** cancels the modal cleanly.
- **Automatic Next-Bill Selection:** After adding a bill or deposit to its register, Bills & Deposits now automatically selects the next entry at the top of the list so you can work through upcoming bills and deposits back-to-back without re-selecting each row.

## 0.13.1

- **Multi-Mac Backups in Shared Folders:** New backups now include the Mac's name in the filename and show a **Mac** column in **File ▸ Backups…** (and in the **Restore Backup** sheet) so you can immediately tell which Mac created each backup when sharing an iCloud Drive folder. Older backups remain fully compatible.
- **Per-Mac Automatic Backup Retention:** Keeping the last *N* automatic backups now applies separately per Mac, so opening or updating MacMoney on a second Mac can no longer prune away your primary Mac's automatic backups.
- **Cleaner Restores & Quit Saves:** Restoring a backup no longer creates a duplicate `(Automatic)` backup right before `(Before restore)`, and MacMoney now explicitly flushes any pending edits to disk before taking the automatic backup on quit.

## 0.13.0

- **Tags & Tag Management:** Create colored tags with optional notes and attach multiple tags to both purchase items and register transactions. Manage, sort, rename, recolor, merge, and delete tags from the new **Tags** sidebar page (with deduplicated totals across linked purchases and charges), or create and toggle tags on the fly from detail panels, right-click menus, the **`T`** shortcut, and multi-tag filters (Match Any / Match All / Untagged).
- **Multi-Business Purchases & Schedule C Roll-Up:** Assign or reassign individual purchase items directly to any active business (different items in the same order can go to different businesses or personal), mark older businesses **Inactive** to hide them from pickers while preserving historical reports, and review each business's purchases in its own **Purchases** tab. Business-tagged purchase items now roll up automatically into **Schedule C**, **Profit & Loss**, and **All Businesses** using the linked charge date without double-counting linked card charges.
- **Checking & Credit Card Multiselect, Bulk Actions, & Tax-Year Filters:** Shift-click or ⌘-click multiple rows in any account register, Find Transactions, or Payees to bulk-assign Business/Personal, Schedule C lines, Business %, Categories, Tags, or Cleared status—with full `⌘Z` undo. Filter registers by Business/Personal/Unreviewed/Missing Schedule C line, specific tax year, or custom date range, use **`B`**/**`P`**/**`T`** shortcuts, and export any filtered register to CSV.
- **Payee Rules:** Save rules (exact or contains) for recurring vendors to auto-assign Business/Personal, Schedule C lines, and tags on bank import or on demand across unreviewed entries without overwriting already-reviewed transactions.
- **Tax Prep Hub & Accountant Export Package:** New **Tax Prep** page under Business with per-account review progress, a **Schedule C Pre-Flight Audit** (missing lines, unreviewed items, $2,500+ capitalization checks, meals/travel purpose reminders, possible duplicates, unlinked purchases), a side-by-side **Category & Line Matrix**, one-click **NY / State Tax** starter tags, and an **Accountant Package** exporter that produces CSVs (including tags and receipt filenames) plus a printable PDF summary.
- **Purchases Review & Backup Compatibility:** Items marked Personal or Business in multi-item orders now leave **Needs review** immediately. Backups include all tags, tag links, active/inactive business flags, and payee rules, and older `.macmoneybackup` files continue to restore cleanly into 0.13.0.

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
