# Vehicle Costs and Mileage

How to track fuel, insurance, repairs, registration and miles for a vehicle you use in a business. A short version is in the app: click the **?** button in **Vehicles & Mileage**, or **Tag Transactions ▸ Vehicle ▸ About Vehicle Costs…**.

This is general help, not tax advice. Your accountant has the final say.

## 1. Choose one method

| Method | What's deducted on line 9 |
|---|---|
| **Standard mileage rate** | Business miles × the IRS rate, plus business parking and tolls |
| **Actual expenses** | The vehicle's running costs × the business share of its miles, plus business parking and tolls |

- With the standard rate, fuel, insurance and repairs aren't added. The rate already covers them.
- With actual expenses, miles only set the business share. Without costs there is no deduction, and without miles there is no business share.
- A vehicle that has had Section 179, bonus or MACRS depreciation generally has to stay on actual expenses. See [IRS Topic 510](https://www.irs.gov/taxtopics/tc510).

## 2. Set up the vehicle

In the business's **Vehicles & Mileage** tab, add the vehicle, choose the method, and set **Placed in service** to the date on your return. List the vehicle itself in **Assets**, where its depreciation goes on line 13.

## 3. Assign the costs

- **Several at once:** in **Tag Transactions**, select the charges, then choose **Vehicle**, the vehicle, and the type.
- **One at a time:** in the transaction form, set the business, then **Vehicle** and the type.
- **Automatically:** make a [payee rule](#payee-rules-for-a-vehicle).

| Type | What goes in it |
|---|---|
| Gas & fuel | Gas, diesel or charging, for this vehicle only |
| Oil, repairs & maintenance | Oil changes, repairs, parts |
| Tires | Tires, mounting, balancing |
| Insurance | This vehicle's share of the premium |
| Registration & license | Registration, tags, title, inspection |
| Parking & tolls | On business trips. Counted in full with either method |
| Loan interest | Only the interest part of a loan payment. Your accountant may put it on another line |
| Lease payments | Goes on line 20a |
| Washing | Car washes, detailing |
| Other | Roadside assistance and similar |

An assigned cost is counted with the vehicle instead of on its category's Schedule C line, so it isn't counted twice.

**Common mistakes**

- **Setting Business %.** Leave it at 100%. The business share comes from the miles.
- **Assigning the price or loan principal.** Depreciation covers the vehicle's cost.
- **Assigning a whole bill that covers several vehicles.** Split the transaction and assign only this vehicle's part.
- **Assigning fines and tickets.** They aren't deductible.
- **Not keeping receipts,** especially for repairs and tires.

## 4. Log the miles

Log each trip, or [import from MileIQ](importing-mileage.md). Give each business drive a purpose.

With actual expenses, include personal and commuting miles, or enter the year's odometer total, so the business share is right. Driving between home and your regular workplace is commuting, which is never deductible.

## Payee rules for a vehicle

Use a rule when every charge from a payee is for one vehicle, such as its insurance company.

1. Open **Tax Prep ▸ Payee Rules ▸ New Payee Rule…** and enter the payee.
2. Choose the business under **Assign to**, then the **Vehicle** and **Type of cost**.

Or assign one transaction by hand, right-click it, and save it as a payee rule.

Rules run on every bank import. To apply them to transactions you already have, click **Run Rules on Unreviewed**. A rule with a vehicle:

- fills in charges you haven't reviewed, and charges already in that business that have no vehicle or Schedule C line set;
- never changes a vehicle, Schedule C line, personal mark or other business you chose;
- skips charges from before the vehicle was placed in service, and charges you've split;
- pauses while the vehicle is inactive, and turns off if you delete the vehicle.

Don't make a rule for a payee you use for more than one vehicle, such as a gas station. Assign those by hand.

## 5. Check it

- **Vehicles & Mileage** lists the vehicle's transactions and trips together. Choose **Everything**, **Costs** or **Trips**, and turn on **All years** to see its whole history.
  - Double-click a transaction to open it in its register. Right-click to change its type of cost or remove it from the vehicle.
  - The **Note** column says why a cost isn't counted, such as one marked personal, or one the standard mileage rate already covers.
  - **No Vehicle** lists the business's car and truck expenses that aren't assigned to any vehicle. Right-click to assign them.
  - **Export CSV…** saves the list you're looking at.
- Point at **Costs assigned** to see the year's total by type.
- **Schedule C** shows the vehicle's miles, costs and line 9 amount.
- **Tax Prep ▸ Pre-Flight Audit** warns when miles have no costs, when costs have no miles, or when costs won't count because the vehicle uses the standard rate.
