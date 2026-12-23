# Home Office

The **Home Office** tab of a business works out **business use of the home** (Schedule C line 30) for a tax year. It figures both IRS methods side by side from your square feet and the home's bills, and puts the one you choose on Schedule C.

> MacMoney organizes your records; it isn't tax software or tax advice. Have a tax professional review the result.

## Set it up

1. **Tag the home's bills.** Give electric, water, gas, HOA, trash and similar bills one tag, such as *Home Office Bills*. A [payee rule](user-guide.md) can add it to new ones.
2. Open the business ▸ **Home Office** and choose the **tax year**.
3. Enter the **home's square feet**, then **Add Space** for each area used only for the business.
4. Choose the **tag** under **Home bills**. The year's bills appear on the right, grouped by category.
5. Check each cost's **Type**. MacMoney guesses it from the category.
6. For the regular method, enter the **yearly amounts** that aren't tagged transactions: mortgage interest (Form 1098), property tax, home insurance and depreciation.
7. Click **Use This Method** on the one you and your accountant choose. Nothing is on line 30 until then.

Next year, **Copy Setup** brings over the spaces, tag and types. Each year keeps its own figures.

## What counts as business space

- The area must be used **regularly and only** for the business. A studio that's also a guest room doesn't count.
- It generally has to be your **main place of business**. The place where you do the books, scheduling and ordering can qualify when you have no other fixed office for that, even if you earn the income elsewhere.
- Enter each area separately (office, practice studio, storage). Untick one to leave it out while you wait for an answer.
- The IRS storage exception is for **inventory and product samples**. Storage of your own equipment has to meet the regular-and-only test, so ask your accountant.

### Garages and outbuildings

The business share is *business area ÷ total area*, and both have to cover the same places. If the home's square feet leave out the garage, tick **In a garage or building not in the home's square feet** and enter the **whole** garage, even if you use half.

| | Square feet |
|---|---|
| Home, without the garage | 2,100 |
| Studio | 220 |
| Storage in the garage | 130 |
| Whole garage, added to the total | 420 |
| **Business share** | (220 + 130) ÷ (2,100 + 420) = **13.89%** |

A finished basement that's already in the home's square feet needs nothing extra.

## The two methods

| | Simplified | Regular (Form 8829) |
|---|---|---|
| Amount | $5 × square feet, up to 300 ($1,500) | Business share of the home's costs |
| Uses the bills | No | Yes |
| Over the limit | Lost | Carries to next year |
| Depreciation of the home | None | Yes, and it can be taxed when you sell |

You can choose a different method each year. The larger number isn't always the better one: mortgage interest and property tax may already be deducted on Schedule A.

### The limit

The deduction can't be more than the business's **tentative profit** (line 29), so it can't create or add to a loss. With the regular method, costs are allowed in the form's order: interest and taxes, then operating costs, then depreciation.

- **We itemize deductions** on: the business share of interest and property tax is allowed even in a loss, because it's deductible anyway.
- Off: they're limited, and carried forward, like the other costs.

If part of the income is earned **away from home**, such as at events or a client's site, Form 8829 limits the deduction to the income that comes from the home. MacMoney uses the whole tentative profit, so ask your accountant whether the limit is lower. Limits on Schedule A interest and taxes are theirs to apply too.

## Types of cost

| Type | Form 8829 line | Examples |
|---|---|---|
| Mortgage interest | 10, or 16 with the standard deduction | Interest only |
| Real estate taxes | 11, or 17 with the standard deduction | Property tax |
| Insurance | 18 | Homeowners or renters |
| Rent | 19 | Rent for the home |
| Repairs and maintenance | 20 | Furnace service, plumbing repair |
| Utilities | 21 | Electric, gas, water and sewer, trash |
| Other | 22 | HOA dues, security |
| Leave out | none | Mortgage payments, improvements, anything personal |

- **Office only:** tick it for a cost that was only for the business space, such as painting the studio. All of it counts instead of a share.
- **Improvements**, such as a remodel or a new roof, are usually depreciated. Set them to **Leave out** and give them to your accountant.
- **Phone, and internet used for the business** are often deducted by business-use % on their own line instead. Don't count them in both places.

## Common mistakes

- **Putting home utilities on line 25.** That line is for a separate business location. Leave the bills personal and tag them.
- **Setting a business % on the bills.** The share comes from the square feet. MacMoney uses the full bill.
- **Tagging a bill that's already assigned to a business.** It's listed as already counted and left out, so it isn't deducted twice. Clear its business to share it here.
- **Adding property tax twice**, as a tagged bill and a yearly amount.

## Where it shows up

- **Schedule C:** lines 29 and 30, with the figures behind them. Only for a full tax year with no tag filter, because the limit depends on the whole year's profit.
- **Profit & Loss**, for the same full year.
- **Pre-Flight Audit:** missing square feet, no method chosen, or bills already counted elsewhere.
- **Accountant Package:** `07-Home-Office.csv` has both methods, every cost and every bill. The summary PDF shows the method and share.

## Sources

- [Form 8829](https://www.irs.gov/pub/irs-pdf/f8829.pdf) and its [instructions](https://www.irs.gov/pub/irs-pdf/i8829.pdf)
- [Topic 509, Business use of home](https://www.irs.gov/taxtopics/tc509)
- [Simplified option](https://www.irs.gov/businesses/small-businesses-self-employed/simplified-option-for-home-office-deduction)
- [Publication 587](https://www.irs.gov/publications/p587)
