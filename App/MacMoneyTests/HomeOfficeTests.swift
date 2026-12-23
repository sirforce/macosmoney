import XCTest
import SwiftData
@testable import MacMoney

@MainActor
final class HomeOfficeTests: XCTestCase {
    private func setup(_ configure: (inout HomeOfficeYear) -> Void) -> HomeOfficeYear {
        var s = HomeOfficeYear()
        s.homeSqFt = 2_000
        s.spaces = [.init(name: "Office", sqFt: 200)]
        configure(&s)
        return s
    }

    func testBusinessShareCountsAGarageOnBothSides() {
        var s = setup { _ in }
        XCTAssertEqual(s.businessShare, 0.10, accuracy: 0.00001)
        // Half of a 500 sq ft garage that isn't in the home's 2,000: 450 of 2,500.
        s.spaces.append(.init(name: "Garage", sqFt: 250, addedSqFt: 500))
        XCTAssertEqual(s.totalSqFt, 2_500)
        XCTAssertEqual(s.businessShare, 0.18, accuracy: 0.00001)
        s.spaces[1].isIncluded = false
        XCTAssertEqual(s.businessShare, 0.10, accuracy: 0.00001)
        XCTAssertEqual(HomeOfficeYear().businessShare, 0)
    }

    func testSimplifiedMethodCapsAreaAndNeverMakesALoss() {
        func sheet(_ sqFt: Int, profit: Int) -> HomeOfficeWorksheet {
            HomeOfficeWorksheet(year: 2026, setup: setup { $0.spaces = [.init(sqFt: sqFt)]; $0.method = .simplified }, tentativeProfit: profit, bills: [])
        }
        XCTAssertEqual(sheet(150, profit: 9_000_00).line30Cents, 750_00)
        XCTAssertEqual(sheet(450, profit: 9_000_00).line30Cents, 1_500_00)
        XCTAssertEqual(sheet(150, profit: 400_00).line30Cents, 400_00)
        XCTAssertEqual(sheet(150, profit: -5_000_00).line30Cents, 0)
        XCTAssertTrue(sheet(150, profit: -5_000_00).reminders.contains { $0.contains("doesn't carry") })
    }

    func testRegularMethodFollowsForm8829sOrderAndCarryovers() {
        // 10% business: interest 1,000 + operating 300 + 200 carried, depreciation 400 + 100 carried.
        func sheet(profit: Int, itemizes: Bool) -> HomeOfficeWorksheet {
            HomeOfficeWorksheet(year: 2026, setup: setup {
                $0.method = .regular; $0.itemizes = itemizes
                $0.mortgageInterestCents = 10_000_00; $0.insuranceCents = 3_000_00
                $0.carriedOperatingCents = 200_00; $0.depreciationCents = 400_00; $0.carriedDepreciationCents = 100_00
            }, tentativeProfit: profit, bills: [])
        }
        XCTAssertEqual(sheet(profit: 50_000_00, itemizes: true).line30Cents, 2_000_00)
        // Room for the interest and operating costs, but only 100 of the depreciation.
        let tight = sheet(profit: 1_600_00, itemizes: true).regular
        XCTAssertEqual([tight.interestAndTaxes, tight.allowedOperating, tight.allowedDepreciation], [1_000_00, 500_00, 100_00])
        XCTAssertEqual([tight.carryOperating, tight.carryDepreciation], [0, 400_00])
        // A loss: only what's on Schedule A is still allowed.
        let loss = sheet(profit: -100_00, itemizes: true).regular
        XCTAssertEqual([loss.allowed, loss.carryOperating, loss.carryDepreciation], [1_000_00, 500_00, 500_00])
        // With the standard deduction the interest is limited and carried like the rest.
        let standard = sheet(profit: -100_00, itemizes: false).regular
        XCTAssertEqual([standard.allowed, standard.carryOperating, standard.carryDepreciation], [0, 1_500_00, 500_00])
    }

    func testGuessesWhatEachBillIs() {
        let expected: [(String, HomeOfficeYear.Kind)] = [
            ("Bills : Electricity", .utilities), ("Bills : Water & Sewer", .utilities), ("Bills : Natural Gas/Oil", .utilities),
            ("Household : Homeowners Association", .other), ("Housing : HOA Dues", .other), ("Housing : Home Insurance", .insurance),
            ("Homeowners Insurance", .insurance), ("Housing : Property Tax", .realEstateTaxes), ("Bills : Mortgage Payment", .leaveOut),
            ("Interest Expense : Mortgage", .mortgageInterest), ("Repairs & Maintenance", .repairs), ("Rent", .rent), ("Parental care", .other),
        ]
        for (name, kind) in expected { XCTAssertEqual(HomeOfficeYear.Kind.guess(name), kind, name) }
    }

    func testTaggedBillsReachLine30Once() throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = ModelContext(container)
        let biz = Business(name: "Band"), other = Business(name: "Shop")
        let checking = Account(name: "Checking"), tag = Tag(name: "Home")
        [biz, other].forEach(ctx.insert); ctx.insert(checking); ctx.insert(tag)
        func cat(_ name: String, _ line: TaxLine?, _ kind: MacMoney.CategoryKind = .expense) -> MacMoney.Category {
            let c = MacMoney.Category(name: name, kind: kind); c.scheduleCLine = line?.rawValue; ctx.insert(c); return c
        }
        let gigs = cat("Gigs", .grossReceipts, .income), electric = cat("Electric", nil), hoa = cat("HOA", nil), paint = cat("Painting", nil)
        let phone = cat("Phone", .utilities)
        @discardableResult func entry(_ cents: Int, _ c: MacMoney.Category?, year: Int = 2026, _ configure: (Entry) -> Void = { _ in }) -> Entry {
            let e = Entry(account: checking, date: Day.date(year: year, month: 6, day: 1), amountCents: cents)
            e.category = c; configure(e); ctx.insert(e); return e
        }
        let home: (Entry) -> Void = { $0.tags = [tag.uuid] }
        entry(10_000_00, gigs) { $0.business = biz }
        entry(-1_000_00, electric, home)
        entry(100_00, electric, home)                                                    // a refund
        entry(-500_00, hoa) { $0.tags = [tag.uuid]; $0.isPersonal = true }               // personal is fine
        entry(-300_00, paint, home)
        entry(-700_00, electric)                                                         // not tagged
        entry(-900_00, electric, year: 2025, home)
        entry(-50_00, electric) { $0.tags = [tag.uuid]; $0.isVoid = true }
        entry(-50_00, nil) { $0.tags = [tag.uuid]; $0.transferAccount = checking }
        entry(-80_00, phone) { $0.tags = [tag.uuid]; $0.business = biz }                 // already on line 25
        entry(-60_00, electric) { $0.tags = [tag.uuid]; $0.business = other; $0.taxLine = .utilities }
        entry(-200_00, electric) { $0.business = biz; $0.taxLine = .homeOffice }          // put on line 30 by hand
        // A split: only the tagged half is a home bill.
        let split = entry(-100_00, nil)
        for (cents, tagged) in [(-40_00, true), (-60_00, false)] {
            let line = Entry(account: nil, date: split.date, amountCents: cents)
            line.splitParent = split; line.category = hoa; if tagged { line.tags = [tag.uuid] }
            ctx.insert(line)
        }
        try ctx.save()

        let range = Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31)
        func report(_ r: ClosedRange<Date>? = nil) -> ScheduleCReport { ScheduleCReport(business: biz, range: r ?? range, context: ctx) }
        // Before it's set up, line 30 is what was put there.
        XCTAssertEqual(report().cents(.homeOffice), 200_00)

        var s = setup { $0.tagUUID = tag.uuid; $0.directGroups = ["Painting"] }
        biz.setHomeOffice(s, year: 2026)
        XCTAssertEqual(report().cents(.homeOffice), 200_00, "nothing changes until a method is chosen")
        XCTAssertTrue(TaxPrepAudit.run(range: range, business: biz, context: ctx).findings.contains { $0.title == "Check the home office" })
        s.method = .regular
        biz.setHomeOffice(s, year: 2026)
        var r = report()
        let h = try XCTUnwrap(r.homeOffice)
        // Electric 1,000 − 100 + 200, HOA 500 + 40, at 10%; painting in full.
        XCTAssertEqual(h.groups.map(\.name), ["Electric", "HOA", "Painting"])
        XCTAssertEqual(h.groups.map(\.cents), [1_100_00, 540_00, 300_00])
        XCTAssertEqual(h.groups.map(\.businessCents), [110_00, 54_00, 300_00])
        XCTAssertEqual(h.conflicts.map(\.cents).sorted(), [60_00, 80_00])
        XCTAssertEqual(r.cents(.homeOffice), 464_00)
        // Line 28 leaves the home office out; line 31 takes it off once.
        XCTAssertEqual(r.totalExpenses, 80_00)
        XCTAssertEqual(r.tentativeProfit, 9_920_00)
        XCTAssertEqual(r.netProfit, 9_920_00 - 464_00)
        XCTAssertTrue(r.csv().contains("30,Business use of home,464"))

        s.method = .simplified
        biz.setHomeOffice(s, year: 2026)
        r = report()
        XCTAssertEqual(r.cents(.homeOffice), 1_000_00)
        // Part of a year has no worksheet, since the limit needs the whole year's profit.
        XCTAssertNil(report(range.lowerBound...Day.date(year: 2026, month: 6, day: 30)).homeOffice)
        XCTAssertEqual(ScheduleCReport(business: other, range: range, context: ctx).cents(.homeOffice), 0)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("HomeOffice-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = try AccountantExporter.exportPackage(for: [biz], range: range, context: ctx, to: folder)
        let csv = try XCTUnwrap(files.first { $0.lastPathComponent == "07-Home-Office.csv" })
        let text = try String(contentsOf: csv, encoding: .utf8)
        XCTAssertTrue(text.contains("Simplified,1000,1000"))
        XCTAssertTrue(text.contains("Tagged but counted elsewhere"))
    }

    func testYearsAreKeptApartAndOlderSettingsStillOpen() throws {
        let biz = Business(name: "Band")
        var s = setup { $0.method = .regular; $0.insuranceCents = 5; $0.carriedOperatingCents = 6; $0.kinds = ["A": .repairs] }
        biz.setHomeOffice(s, year: 2025)
        XCTAssertTrue(biz.homeOffice(2026).isEmpty)
        XCTAssertEqual(biz.homeOfficeYear(before: 2026), 2025)
        XCTAssertNil(biz.homeOfficeYear(before: 2025))
        let next = biz.homeOffice(2025).copiedForNewYear
        XCTAssertEqual(next.spaces, s.spaces)
        XCTAssertEqual(next.kinds, s.kinds)
        XCTAssertEqual([next.insuranceCents, next.carriedOperatingCents], [0, 0])
        XCTAssertEqual(next.method, .undecided)
        s = HomeOfficeYear()
        biz.setHomeOffice(s, year: 2025)
        XCTAssertEqual(biz.homeOfficeJSON, "")
        // Unknown and missing values don't lose the rest.
        biz.homeOfficeJSON = #"{"2026":{"homeSqFt":1800,"method":"later","extra":1}}"#
        XCTAssertEqual(biz.homeOffice(2026).homeSqFt, 1_800)
        XCTAssertEqual(biz.homeOffice(2026).method, .undecided)
    }
}
