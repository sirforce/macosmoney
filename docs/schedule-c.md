# Schedule C & Businesses

MacMoney tracks income and expenses for one or more **sole-proprietor businesses** and produces a draft **IRS Schedule C** (Profit or Loss From Business) for each, ready to hand to your accountant.

> MacMoney organizes your records; it isn't tax software or tax advice. Have a tax professional review the result.

## Concepts

| Term | Meaning |
|---|---|
| **Business** | A sole proprietorship with its own Schedule C. Add as many as you need. |
| **Business account** | An account linked to a business. Everything in it counts toward that business unless marked personal. |
| **Mixed account** | A personal account that also holds business transactions. Tag those transactions individually. |
| **Tax line** | The Schedule C line a transaction belongs on, usually set once per **category**. |
| **Business-use %** | The part of a transaction that's business (for example 50% of a phone bill). |

### Which business does a transaction count toward?

The first of these that applies:

1. the transaction's own **Business** tag (set from Tag Transactions, the register's right-click menu, or the form);
2. its **vehicle's** business;
3. its **split parent's** business;
4. its **account's** business.

A transaction marked **Personal** never counts, even in a business account.

### Which line?

The transaction's own **tax line override**, if it has one; otherwise its **category's** Schedule C line. Transfers between accounts are skipped unless you set a line on them explicitly.

## Setting up

1. **Add Business…** in the sidebar. Enter a name, plus an EIN and notes if you like.
2. **Link accounts** that are business-only: right-click the account ▸ **Edit** ▸ *Business*.
3. **Tax Line Setup** tab: map each category you use for business to a Schedule C line. You only do this once; it applies to every year and every business, and survives re-import from Money.
4. **Assets** tab: enter equipment and its yearly depreciation from your accountant's schedule (see [Assets and depreciation](#assets-and-depreciation)).
5. **Tag Transactions** tab, for mixed accounts:
   - Filter by account, period, and a **Show** option: All, Not tagged, This business, This business with no tax line, Marked personal. Search payee, memo or category, and hide transfers.
   - Select rows (⌘A for all), then **Tag as *Business***, **Personal**, **Tax Line**, **Business %**, **Vehicle**, or **Clear Tags** to go back to the account's default.
   - The **Line** column is orange where a business transaction still has no line.

You can also tag one transaction at a time: right-click it in a register ▸ **Business**, or use the business row in the transaction form.

## Schedule C lines

| Part | Lines |
|---|---|
| **I · Income** | 1 Gross receipts · 2 Returns & allowances · 6 Other income |
| **II · Expenses** | 8 Advertising · 9 Car & truck · 10 Commissions & fees · 11 Contract labor · 12 Depletion · 13 Depreciation · 14 Employee benefits · 15 Insurance · 16a Mortgage interest · 16b Other interest · 17 Legal & professional · 18 Office · 19 Pension & profit-sharing · 20a Rent: vehicles & equipment · 20b Rent: other property · 21 Repairs · 22 Supplies · 23 Taxes & licenses · 24a Travel · 24b Meals (50%) · 25 Utilities · 26 Wages · 27a Other expenses · 30 Home office |
| **III · Cost of goods sold** | 36 Purchases · 37 Labor · 38 Materials & supplies · 39 Other costs |
| **Tracked, not deducted** | Capital purchase (for depreciation, ask your accountant) · Not deductible |

**Meals (24b)** are counted at 50% automatically. **Business-use %** applies on top.

## Vehicles

**Vehicles & Mileage** tab:

1. Add a vehicle, link it to the business, and set the date placed in service.
2. Choose a method:
   - **Standard mileage rate:** business miles × the IRS rate for the year, plus business parking and tolls.
   - **Actual expenses:** the vehicle's fuel, repairs, tires, insurance, registration, interest and so on, multiplied by the **business-use %** (business miles ÷ total miles). Lease payments go to line 20a.
3. **Log trips** (date, miles, business / commuting / personal, purpose), or enter yearly odometer totals. Already use MileIQ? **Import from MileIQ…** brings in the drives; see [Importing Mileage from MileIQ](importing-mileage.md).
4. **No longer using a vehicle?** Turn off **Active** to keep its history. To remove it and its trips, select it and click the trash button; transactions assigned to it stay with the business but need a Schedule C line.
5. Tag vehicle expenses: Tag Transactions ▸ **Vehicle**, the transaction form's vehicle and expense type, or a payee rule. [Vehicle Costs and Mileage](vehicle-costs.md) covers what goes where and the common mistakes.
6. **See everything for a vehicle:** its transactions and trips are in one list, with a filter for car expenses that have no vehicle yet, and **Export CSV…**.

**IRS standard mileage rates** are editable under **IRS Rates…**. Each trip uses the rate for its date. Built-in values (cents per mile, from [irs.gov](https://www.irs.gov/tax-professionals/standard-mileage-rates); 2015–2020 are included too):

| Year | Rate | From July 1 |
|---|---|---|
| 2021 | 56 | |
| 2022 | 58.5 | 62.5 |
| 2023 | 65.5 | |
| 2024 | 67 | |
| 2025 | 70 | |
| 2026 | 72.5 | 76 |
| 2027 and later | *enter when the IRS publishes them* | |

If you enter a different rate for 2022 or 2026, such as a blended one, it covers the whole year unless you also fill in **From July 1**.

## Home office

**Home Office** tab: enter the home's square feet and each area used only for the business, and choose the tag on the home's bills. MacMoney figures the simplified method and the regular method (Form 8829) side by side, with the profit limit and carryovers, and puts the one you choose on **line 30**. Leave the bills themselves personal; don't put them on line 25. See [Home Office](home-office.md).

## Assets and depreciation

Equipment, computers and furniture are usually deducted over several years rather than when you buy them. The **Assets** tab keeps that list for each business.

- **Add Asset**, then enter its description, the date it was placed in service, its cost and the method as your accountant's schedule words it ("5-yr MACRS", "Section 179").
- **Already have a depreciation schedule?** **Import ▸ Import from CSV…** brings in the whole list at once. See [Importing Assets and Depreciation](importing-assets.md).
- **Estimate:** tick it beside a year's amount that is a projection. Reports label it, and Tax Prep reminds you until you enter the filed figure.
- **Depreciation by tax year:** enter each year's amount from the schedule. If the asset already has history you don't want to type year by year, put the total so far in **Before the years below**.
- Each year's amounts go on **line 13** of that year's Schedule C, and appear in Profit & Loss and the CSV export.
- The list shows cost, the selected year's amount (an asterisk marks an estimate), the total depreciated and what remains. An asset depreciated beyond its cost is shown in red. Click a heading to sort, or use the filter and search to narrow the list; the totals at the top always cover the whole business.
- When an asset is sold or scrapped, tick **Sold, scrapped or no longer used** and set the date. Its past depreciation stays on the years it was claimed.

**MacMoney only estimates the first year** of something you've just bought. The method, Section 179 and bonus depreciation are tax decisions, so the numbers here should be the ones your accountant filed. The most recent depreciation schedule (the worksheet that goes with Form 4562) is all you need to get started: it lists every asset with its cost, date, prior depreciation and current-year amount.

A year's depreciation counts in a report that includes that year's December 31. A tax-year report always does; a custom range that stops mid-year doesn't include that year's depreciation yet.

### Creating an asset from a purchase

Purchases marked **Equipment / asset purchase** stay out of your expenses, so nothing is deducted for them until they're in Assets. The **Schedule C** and **Assets** tabs and the Pre-Flight Audit list any that aren't.

1. Click **Create Assets…** there. Or right-click one or more transactions, in a register or Tag Transactions, and choose **Create Asset…**.
2. Tick every payment for the item. A deposit and its balance make one asset; two different items are two assets.
3. Check the description, and set **Placed in service** to the day it was ready to use, which can be later than the day you paid.
4. Choose an estimate for the first year, or **Enter it later**:

| Choice | First-year amount | Typically for |
|---|---|---|
| 7-year MACRS | 14.29% of cost | Most equipment and furniture |
| 5-year MACRS | 20% of cost | Computers and equipment used with them |
| Section 179 | Full cost | Elected on the return, limited by business income |

The rates are the half-year ones in [IRS Publication 946](https://www.irs.gov/publications/p946). MacMoney warns you when more than 40% of the year's cost was placed in service after September, because mid-quarter rates may apply instead. The amount is marked as an estimate. Replace it with your accountant's figure, and enter later years from their schedule.

- **Already in the list?** If an asset has the same cost and a date close to the purchase, MacMoney says **Looks like** and doesn't report it as missing. Click **Link** to confirm. For anything else, choose the asset under **Asset** instead of **New asset**.
- **Another payment for an asset you have:** choose the asset and turn on **Add to its cost**.
- **Not equipment yet?** A transaction on another line moves to Equipment / asset purchase, so its cost isn't deducted twice. If it was assigned to a vehicle, that is cleared.
- **Items of $2,500 or less** can often be deducted in full as an expense if your return makes the de minimis election. Ask your accountant before listing them as assets.
- Select an asset to see the purchases it's linked to, or to unlink one. If you delete the asset, its purchases show as not in Assets again.

## Reports

- **Schedule C** tab: the selected business for a **tax year** or custom range, laid out by part and line.
  - Click a line to see the transactions behind it.
  - A banner lists business transactions that still need a line.
  - Includes a vehicle worksheet showing the method used and the amounts.
  - **Export CSV** gives the summary, the vehicle worksheet and the full transaction detail.
- **Profit & Loss** tab: income and expenses by category, with a monthly bar chart.
- **All Businesses** (sidebar, once you have two or more): every business side by side.

## Multiple businesses

Each business has its own accounts, purchase items, tags, vehicles, assets and Schedule C. A transaction or purchase item counts toward one business at a time, while custom tags can group items across any businesses or personal spending. Different items in the same order can be assigned to different businesses or personal. When a purchase is linked to a register charge and has reviewed items, the itemized purchase items replace that charge on Schedule C and Profit & Loss using the linked charge's date (unlinked purchases use the purchase's ship/order date). Businesses can be marked inactive in Business Settings to hide them from assignment pickers while preserving historical reports. Category-to-line mappings are shared, since a category such as *Office Supplies* means the same thing for every business. The line can still be overridden on any transaction.
