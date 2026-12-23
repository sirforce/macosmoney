# Importing Assets and Depreciation

Bought something new and already have the transaction in MacMoney? [Create an asset from the purchase](schedule-c.md#creating-an-asset-from-a-purchase) instead.

A business that already has equipment on a depreciation schedule can bring that history into its **Assets** tab from a CSV file. This is usually done once. A new business with no history doesn't need it: add assets as you buy them.

MacMoney records depreciation; it doesn't calculate it. The amounts should be the ones on the return you filed. This page isn't tax advice.

## 1. Find the right report

You need the **asset-by-asset list**, with one row per item. Form 4562 mostly shows totals, so it isn't enough.

| Where the return came from | What the report is usually called |
|---|---|
| TurboTax | *Depreciation and Amortization Report*, in the PDF that includes all worksheets (not the filing copy) |
| An accountant | *Federal Asset Report* or *depreciation schedule*. If your copy doesn't have it, ask for "the federal depreciation schedule, asset by asset" |

Names vary between programs and years. Searching the PDF for `4562`, `asset report`, `depreciation report` or `MACRS` finds it in most of them.

- Use the most recently **filed** year, and the **regular federal** report. AMT and state versions look the same but can have different amounts.
- A *Future Depreciation Report*, if there is one, has next year's projected amounts.

## 2. Make the CSV

In **Business ▸ Assets**, choose **Import ▸ Save CSV Template…**, then fill it in with one row per asset:

```csv
Asset,Placed in Service,Cost,Method,Prior Depreciation,2025,2026 est,Notes
Example camera,2023-04-15,3000.00,5-yr MACRS 200DB HY,1560.00,576.00,345.60,
Example printer,2024-08-22,900.00,Section 179,900.00,0,0,Fully written off in 2024
```

| Column | What goes in it |
|---|---|
| **Asset** | Required. The description from the report |
| **Placed in Service** | Required. `2024-08-22` or `8/22/2024` |
| **Cost** | Required. The original cost, not the "basis for depreciation" and not what's left |
| **Method** | The report's own wording |
| **Prior Depreciation** | Everything taken before the first year column, **including Section 179 and bonus depreciation** |
| **2025** (any year) | That tax year's total for the asset, Section 179 and bonus included. Add as many year columns as you like |
| **2026 est** | A year followed by `est` is a projection. It's marked as an estimate until you replace it |
| **Notes** | Optional |

Watch for these:

- **Section 179 is often in its own column.** Many reports leave earlier Section 179 and bonus amounts out of the "Prior" column. Add them to Prior Depreciation yourself, or the asset will look as if it has more left than it does.
- **One asset can appear twice** in a report: once for its Section 179 amount and once for regular depreciation. Combine them into one row.
- **Vehicles on the standard mileage rate** don't belong here. The rate already includes depreciation.
- **Home office** and items listed at zero cost can be left out.
- Put quotes around amounts that contain commas: `"3,000.00"`.

## 3. Check it, then import

Choose **Import ▸ Import from CSV…**. Nothing is saved until you click **Import**. The preview shows:

- which assets are new and which are already there;
- each year's total. Type **line 13** from that business's filed Schedule C to compare them;
- assets with more depreciation than cost, in red.

If a cell can't be read, the preview says which row, and nothing is imported until it's fixed. MacMoney takes a backup before importing.

**Importing again is safe.** An asset with the same name, date and cost is updated, not added twice. Your own notes and any earlier years already listed are kept.

### If an asset is written off beyond its cost

Total depreciation can't be more than what the asset cost. A common cause is a change of tax software: the Section 179 taken in an earlier year isn't carried into the new program, which then depreciates the full cost again.

Compare the last report from the old software with the first from the new one. For each asset, cost minus Section 179, bonus and prior depreciation is the most that can still be taken. Import the amounts **as filed** so your records match the return, and ask your tax preparer whether the return needs correcting. **Tax Prep ▸ Pre-Flight Audit** keeps the asset flagged.

## 4. Each year after that

1. Add new equipment with **Add Asset** when you put it to use. Set a disposed date on anything sold or scrapped.
2. When the return is filed, enter each asset's final amount and untick **Estimate**, or import a CSV with that year's column.
3. Check that the year's total matches line 13.

The Pre-Flight Audit warns while a year still uses estimates, and reports label those amounts "(estimate)".

## For AI agents doing this for someone

Tax returns hold Social Security numbers, addresses and income, and this repository is public.

1. **Ask before opening a return.** Find files by name first, and say which pages you intend to read.
2. **Find the pages, then read only those.** Print page numbers and matching labels before any page text. Mask Social Security and employer numbers in the output.
3. **On a Mac without PDF tools,** a short Swift script using PDFKit works. `PDFPage.string` can scramble table columns. Sorting `selection(for:)?.selectionsByLine()` by position, and joining pieces at the same height, rebuilds the rows.
4. **Compare two years when you can.** The older report may show Section 179 amounts that the newer one's Prior column leaves out.
5. **Prove the numbers before writing the file.** The row count, total cost, prior total and current-year total should match the report's own totals, and the year total should match line 13. Stop if they don't.
6. **Copy amounts as filed.** Report anything that looks wrong; don't correct it in the CSV. Questions about whether a deduction is right belong to the person's tax preparer.
7. **Save the CSV outside the repository**, and delete any extracted text. Never put real figures in commits, issues, tests or documentation.

The reader is [`AssetImport.swift`](../App/MacMoney/Support/AssetImport.swift), and [`AssetImportTests.swift`](../App/MacMoneyTests/AssetImportTests.swift) has examples of files it accepts and rejects. To check a finished CSV with the real reader and without opening the app's data, run the tests with `TEST_RUNNER_MACMONEY_ASSETS_CSV=/path/to/assets.csv`; `testRealAssetFile` prints the count and yearly totals.
