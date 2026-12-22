# Importing Mileage from MileIQ

If you track drives in MileIQ, bring them into a business's **Vehicles & Mileage** tab from a MileIQ report. You can import as often as you like: drives already here are updated, not added twice.

## Before you download

In MileIQ:

1. **Classify every drive.** Drives that aren't classified are left out.
2. **Set the right vehicle on each drive.** Miles, method and business-use percentage are kept per vehicle.
3. **Give each business drive a purpose** ("Customer visit", "Supplies"), or a note. A purpose of just "Business" doesn't say why you drove, so MacMoney treats it as missing.
4. **Include personal drives and commuting** if you deduct actual expenses. The business-use percentage needs total miles, from either the drives or the year's odometer total.

Then download the report for the year **as CSV**.

## Import

1. Open the business, then **Vehicles & Mileage ▸ Import from MileIQ…**, and choose the file.
2. For each vehicle in the report, choose the matching vehicle here, a new one, or **Don't import**.
3. Compare the business, commuting and personal miles with the summary in MileIQ.
4. Click **Import**. MacMoney makes a backup first.
5. For a new vehicle, check its **Deduction method** and **Placed in service** date.

## Correcting drives

Make changes in MileIQ, download the report again and import it. Drives are matched by their start and end time, so a new category, vehicle, distance or purpose replaces the old one. Trips you typed in by hand are never changed.

If drives imported earlier are no longer in the report, because you deleted, joined or unclassified them, the preview offers to **remove** them. Leave that off when the report covers only some of your drives, such as one vehicle.

## What comes in

| MileIQ | MacMoney |
|---|---|
| Category Business | Business miles |
| Category Personal | Personal miles, including medical, moving and charity |
| Purpose Commute | Commuting miles, whatever the category |
| Purpose and notes | Purpose |
| Start and stop | From and To |
| Rate and value | Not used. MacMoney applies the IRS rate for each drive's date |
| Parking and tolls | Not imported, so they aren't counted twice. Assign the charges to the vehicle in the register |

Reports in kilometers aren't supported.

## Worth checking with your accountant

- **Deduction method.** The standard mileage rate generally isn't available for a vehicle that has had Section 179, bonus or MACRS depreciation. Use **Actual expenses** for it.
- **Drives from home.** Whether they're business or commuting depends on your home office and where you regularly work.
