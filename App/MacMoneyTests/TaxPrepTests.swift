import XCTest
import SwiftData
@testable import MacMoney

@MainActor
final class TaxPrepTests: XCTestCase {
    private var ctx: ModelContext!

    override func setUpWithError() throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        ctx = ModelContext(container)
    }

    func testPayeeRuleAssignsAVehicleOnlyWhereItBelongs() throws {
        let biz = Business(name: "Studio"), other = Business(name: "Other")
        ctx.insert(biz); ctx.insert(other)
        let van = Vehicle(name: "Van")
        ctx.insert(van)
        van.business = biz
        van.usesStandardRate = false
        van.placedInService = Day.date(year: 2026, month: 2, day: 1)
        let card = Account(name: "Card", kind: .creditCard)
        ctx.insert(card)
        let insurer = Payee(name: "Acme Insurance")
        ctx.insert(insurer)
        func charge(_ month: Int, _ configure: (Entry) -> Void = { _ in }) -> Entry {
            let e = Entry(account: card, date: Day.date(year: 2026, month: month, day: 1), amountCents: -100_00)
            ctx.insert(e)
            e.payee = insurer
            configure(e)
            return e
        }
        let early = charge(1)                                              // before the van
        let open = charge(2)
        let reviewed = charge(3) { $0.business = biz }                      // in the business, no vehicle or line
        let lined = charge(4) { $0.business = biz; $0.taxLine = .insurance } // someone chose a line
        let personal = charge(5) { $0.isPersonal = true }
        let elsewhere = charge(6) { $0.business = other }

        let rule = PayeeRule(payeePattern: "Acme Insurance")
        rule.assignment = .business(biz.uuid)
        rule.taxLine = .insurance                                           // ignored: the vehicle decides
        rule.vehicleUUID = van.uuid
        rule.vehicleExpense = .insurance
        ctx.insert(rule)
        try ctx.save()

        let undo = UndoManager()
        XCTAssertEqual(PayeeRuleEngine.runAllRules(in: ctx, undoManager: undo), 2)
        XCTAssertEqual([open, reviewed].map { $0.vehicle?.uuid }, [van.uuid, van.uuid])
        XCTAssertEqual(open.vehicleExpense, .insurance)
        XCTAssertEqual(open.business?.uuid, biz.uuid)
        XCTAssertNil(open.taxLine)
        XCTAssertNil(early.business, "a cost from before the van was in service isn't the van's")
        XCTAssertEqual(lined.taxLine, .insurance)
        for e in [early, lined, personal, elsewhere] { XCTAssertNil(e.vehicle) }
        XCTAssertEqual(PayeeRuleEngine.runAllRules(in: ctx), 0, "nothing left to do")

        // Costs with no miles: nothing is deducted, and the audit says so.
        let y2026 = Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31)
        XCTAssertEqual(van.costs(in: y2026), [.insurance: 200_00])
        XCTAssertTrue(TaxPrepAudit.run(range: y2026, context: ctx).findings.contains { $0.title.hasPrefix("Van:") })
        let trip = MileageEntry(date: Day.date(year: 2026, month: 3, day: 1), tenthMiles: 100, kind: .business, purpose: "Client")
        ctx.insert(trip)
        trip.vehicle = van
        XCTAssertFalse(TaxPrepAudit.run(range: y2026, context: ctx).findings.contains { $0.title.hasPrefix("Van:") })
        XCTAssertEqual(ScheduleCReport(business: biz, range: y2026, context: ctx).vehicles.first?.line9Cents, 200_00)

        undo.undo()
        XCTAssertNil(open.vehicle)
        XCTAssertNil(open.business)
        XCTAssertNil(reviewed.vehicle)

        van.isActive = false
        XCTAssertEqual(PayeeRuleEngine.runAllRules(in: ctx), 0, "rules pause while the vehicle is inactive")
        van.isActive = true

        // Made from an example, then the vehicle is deleted.
        open.business = biz
        open.vehicle = van
        open.vehicleExpense = .insurance
        rule.vehicleUUID = nil
        XCTAssertEqual(PayeeRuleEngine.saveRule(from: open, in: ctx)?.vehicleUUID, van.uuid)
        XCTAssertEqual(rule.vehicleExpense, .insurance)
        try van.delete(from: ctx)
        XCTAssertNil(rule.vehicleUUID)
        XCTAssertFalse(rule.isEnabled)
    }

    func testUnreconciledAndRecentRegisterView() throws {
        let account = Account(name: "Checking", kind: .creditCard)
        ctx.insert(account)
        let today = Day.date(year: 2026, month: 12, day: 23)
        for (days, cents, status) in [(-200, 1, ClearedStatus.cleared), (-200, 2, .reconciled), (-31, 3, .reconciled), (-30, 4, .reconciled),
                                      (0, 5, .uncleared), (5, 6, .uncleared), (5, 7, .reconciled)] {
            let e = Entry(account: account, date: Day.adding(.day, days, to: today), amountCents: cents)
            ctx.insert(e)
            e.status = status
        }
        try ctx.save()
        let index = LedgerIndex()
        index.rebuild(ctx)
        XCTAssertEqual(index.rows.filter { RegisterFilter.unreconciledOrLast30.includes($0, today: today) }.map(\.amount).sorted(), [1, 4, 5, 6])
    }

    func testVehicleActivityListsCostsTripsAndWhatHasNoVehicle() throws {
        let biz = Business(name: "Studio")
        ctx.insert(biz)
        let van = Vehicle(name: "Van")
        ctx.insert(van)
        van.business = biz
        van.usesStandardRate = false
        van.placedInService = Day.date(year: 2026, month: 2, day: 1)
        let card = Account(name: "Card", kind: .creditCard)
        ctx.insert(card)
        func charge(_ year: Int, _ month: Int, _ cents: Int, _ configure: (Entry) -> Void) -> Entry {
            let e = Entry(account: card, date: Day.date(year: year, month: month, day: 5), amountCents: cents)
            ctx.insert(e)
            configure(e)
            return e
        }
        let fuel = charge(2026, 3, -50_00) { $0.vehicle = van; $0.vehicleExpense = .fuel }
        _ = charge(2026, 4, 10_00) { $0.vehicle = van; $0.vehicleExpense = .fuel }                    // refund
        _ = charge(2026, 1, -20_00) { $0.vehicle = van; $0.vehicleExpense = .repairs }                // before in service
        _ = charge(2026, 5, -30_00) { $0.vehicle = van; $0.vehicleExpense = .fuel; $0.isPersonal = true }
        _ = charge(2025, 5, -99_00) { $0.vehicle = van; $0.vehicleExpense = .tires }                  // another year
        let loose = charge(2026, 6, -45_15) { $0.business = biz; $0.taxLine = .carTruck }
        let trip = MileageEntry(date: Day.date(year: 2026, month: 3, day: 9), tenthMiles: 123, kind: .business, purpose: "Client, downtown")
        ctx.insert(trip)
        trip.vehicle = van
        try ctx.save()

        let y2026 = Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31)
        func activity() -> VehicleActivity { VehicleActivity(vehicle: van, range: y2026, context: ctx) }
        var a = activity()
        XCTAssertEqual(a.rows(.everything).count, 5)
        XCTAssertEqual(a.rows(.costs).map(\.cents), [30_00, -10_00, 50_00, 20_00])
        XCTAssertEqual(a.countedCents, 60_00)
        XCTAssertEqual(a.countedCents, ScheduleCReport(business: biz, range: y2026, context: ctx).vehicles.first?.totalExpenseCents, "agrees with Schedule C")
        XCTAssertEqual(a.uncounted.map(\.note), ["Not counted: marked personal"])
        XCTAssertEqual(a.costs.last?.note, "Check: before it was placed in service")
        XCTAssertEqual(a.unassigned.map(\.cents), [45_15])
        let csv = VehicleActivity.csv(a.rows(.everything), vehicle: van.name)
        XCTAssertEqual(csv.split(separator: "\n").count, 6)
        XCTAssertTrue(csv.contains("Business trip,\"Client, downtown\",,,,,12.3,,"), csv)

        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        VehicleActivity.assign([loose], to: van, as: .parkingTolls, in: ctx, undoManager: undo)
        undo.endUndoGrouping()
        a = activity()
        XCTAssertTrue(a.unassigned.isEmpty)
        XCTAssertEqual(a.countedCents, 105_15)
        undo.undo()
        XCTAssertNil(loose.vehicle)
        XCTAssertEqual(activity().unassignedCents, 45_15)

        XCTAssertNil(fuel.business)
        VehicleActivity.unassign([fuel], in: ctx, undoManager: nil)
        XCTAssertNil(fuel.vehicle)
        XCTAssertNil(fuel.vehicleExpense)
        XCTAssertEqual(fuel.business?.uuid, biz.uuid, "it had its business only through the vehicle")

        van.usesStandardRate = true
        XCTAssertEqual(activity().countedCents, 0, "the mileage rate covers fuel and repairs")
    }

    func testAssetsFromPurchases() throws {
        let biz = Business(name: "Studio")
        ctx.insert(biz)
        let card = Account(name: "Card", kind: .creditCard)
        ctx.insert(card)
        card.business = biz
        func buy(_ month: Int, _ cents: Int, _ line: TaxLine) -> Entry {
            let e = Entry(account: card, date: Day.date(year: 2026, month: month, day: 2), amountCents: -cents)
            ctx.insert(e)
            e.taxLine = line
            return e
        }
        let deposit = buy(9, 1_000_00, .capitalPurchase), balance = buy(10, 5_000_00, .capitalPurchase)
        let listed = buy(3, 700_49, .capitalPurchase), other = buy(4, 700_49, .capitalPurchase)
        let supplies = buy(2, 3_000_00, .supplies)
        supplies.businessPercent = 50
        // Already on the accountant's list, in whole dollars.
        let imported = Asset(name: "Microphones")
        ctx.insert(imported)
        imported.businessUUID = biz.uuid
        imported.placedInService = Day.date(year: 2026, month: 3, day: 5)
        imported.costCents = 700_00
        try ctx.save()

        let y2026 = Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31)
        func report() -> ScheduleCReport { ScheduleCReport(business: biz, range: y2026, context: ctx) }
        XCTAssertEqual(Set(report().missingAssets.map(\.id)), [deposit.uuid, balance.uuid, other.uuid], "one asset accounts for only one purchase")
        func finding() -> TaxPrepAudit.AuditFinding? {
            TaxPrepAudit.run(range: y2026, context: ctx).findings.first { $0.title == "Equipment purchases not in Assets" }
        }
        XCTAssertEqual(finding()?.count, 3)
        XCTAssertEqual(finding()?.totalCents, 6_700_49)

        // A deposit and balance make one asset.
        let horn = Asset(name: "Saxophone")
        horn.businessUUID = biz.uuid
        ctx.insert(horn)
        AssetPurchase.link(AssetPurchase.from([deposit, balance], business: biz, in: ctx), to: horn, business: biz, addingCost: true, in: ctx)
        XCTAssertEqual(horn.costCents, 6_000_00)
        XCTAssertEqual(horn.sources, [deposit.uuid, balance.uuid])
        XCTAssertEqual(report().missingAssets.map(\.id), [other.uuid])

        // Linking to one that's listed leaves its cost alone.
        AssetPurchase.link(AssetPurchase.from([listed], business: biz, in: ctx), to: imported, business: biz, addingCost: false, in: ctx)
        XCTAssertEqual(imported.costCents, 700_00)

        // An expense that becomes an asset leaves its expense line, and only the business share counts.
        XCTAssertEqual(report().cents(.supplies), 1_500_00)
        let offered = AssetPurchase.from([supplies], business: biz, in: ctx)
        XCTAssertEqual(offered.map(\.cents), [1_500_00])
        XCTAssertEqual(offered.map(\.isEquipment), [false])
        let desk = Asset(name: "Desk")
        desk.businessUUID = biz.uuid
        ctx.insert(desk)
        AssetPurchase.link(offered, to: desk, business: biz, addingCost: true, in: ctx)
        XCTAssertEqual(report().cents(.supplies), 0)
        XCTAssertEqual(desk.costCents, 1_500_00)

        // Deleting the asset brings the purchase back to the list.
        ctx.delete(desk)
        try ctx.save()
        XCTAssertEqual(Set(report().missingAssets.map(\.id)), [other.uuid, supplies.uuid])

        // Personal transactions and other businesses' aren't offered.
        let personal = buy(5, 100_00, .capitalPurchase)
        personal.isPersonal = true
        XCTAssertTrue(AssetPurchase.from([personal], business: biz, in: ctx).isEmpty)
        let elsewhere = Business(name: "Other")
        ctx.insert(elsewhere)
        XCTAssertTrue(AssetPurchase.from([deposit], business: elsewhere, in: ctx).isEmpty)
    }

    func testFirstYearEstimates() {
        XCTAssertEqual(FirstYearDepreciation.sevenYear.cents(cost: 10_000_00), 1_429_00)
        XCTAssertEqual(FirstYearDepreciation.fiveYear.cents(cost: 10_000_00), 2_000_00)
        XCTAssertEqual(FirstYearDepreciation.section179.cents(cost: 10_000_00), 10_000_00)
        XCTAssertNil(FirstYearDepreciation.later.cents(cost: 10_000_00))
        let spring = Asset(name: "A")
        spring.placedInService = Day.date(year: 2026, month: 2, day: 1)
        spring.costCents = 6_000_00
        let fall = Day.date(year: 2026, month: 10, day: 1)
        XCTAssertFalse(FirstYearDepreciation.isMidQuarter(assets: [spring], adding: 4_000_00, placed: fall), "exactly 40% isn't over")
        XCTAssertTrue(FirstYearDepreciation.isMidQuarter(assets: [spring], adding: 4_001_00, placed: fall))
        XCTAssertFalse(FirstYearDepreciation.isMidQuarter(assets: [spring], adding: 9_000_00, placed: Day.date(year: 2026, month: 9, day: 30)))
        spring.method = "Section 179"
        XCTAssertTrue(FirstYearDepreciation.isMidQuarter(assets: [spring], adding: 100_00, placed: fall), "Section 179 cost doesn't count")
    }

    func testColumnsNarrowTextBeforeAmounts() {
        let name = FastTableFit.Column(ideal: 200, min: 100, isAmount: false), amount = FastTableFit.Column(ideal: 90, min: 80, isAmount: true)
        XCTAssertEqual(FastTableFit.widths([name, amount], room: 400), [200, 90], "nothing changes when there's room")
        XCTAssertEqual(FastTableFit.widths([name, amount], room: 240), [150, 90])
        XCTAssertEqual(FastTableFit.widths([name, amount], room: 185), [100, 85])
        XCTAssertEqual(FastTableFit.widths([name, amount], room: 50), [100, 80], "never below the minimums")
    }

    func testVehicleReminders() {
        func says(_ standard: Bool, _ miles: Int, _ costs: [VehicleExpense: Int]) -> Bool {
            Vehicle.reminder(usesStandardRate: standard, businessTenths: miles, costs: costs) != nil
        }
        XCTAssertFalse(says(true, 100, [.parkingTolls: 5_00]))
        XCTAssertTrue(says(true, 100, [.fuel: 5_00]))
        XCTAssertTrue(says(false, 100, [.parkingTolls: 5_00]))
        XCTAssertTrue(says(false, 0, [.fuel: 5_00]))
        XCTAssertFalse(says(false, 100, [.fuel: 5_00]))
        XCTAssertFalse(says(false, 0, [:]))
    }

    func testPayeeRulesAutoApplyNeverOverwriteAndUndo() throws {
        let sfe = Business(name: "Sir Force Experience")
        let sax = Business(name: "Sax")
        ctx.insert(sfe); ctx.insert(sax)

        let checking = Account(name: "Checking", kind: .bank)
        ctx.insert(checking)

        let tag = try XCTUnwrap(TagStore.findOrCreate(named: "Software", color: .blue, in: ctx))

        // Saved rule: Adobe -> Sir Force Experience, Line 18 Office, tag "Software"
        let rule = PayeeRule(payeePattern: "Adobe")
        rule.matchExact = false
        rule.assignment = .business(sfe.uuid)
        rule.taxLine = .office
        rule.tags = [tag.uuid]
        ctx.insert(rule)

        let adobePayee = Payee(name: "Adobe")
        ctx.insert(adobePayee)
        let unreviewed = Entry(account: checking, date: Day.date(year: 2026, month: 2, day: 1), amountCents: -59_99)
        unreviewed.payee = adobePayee
        ctx.insert(unreviewed)

        // Already-reviewed entry for Adobe belonging to Sax must NEVER be overwritten by rule!
        let reviewed = Entry(account: checking, date: Day.date(year: 2026, month: 2, day: 5), amountCents: -59_99)
        reviewed.payee = adobePayee
        reviewed.business = sax
        reviewed.taxLine = .supplies
        ctx.insert(reviewed)

        // Already-personal entry must NEVER be overwritten!
        let personal = Entry(account: checking, date: Day.date(year: 2026, month: 2, day: 10), amountCents: -19_99)
        personal.payee = adobePayee
        personal.isPersonal = true
        ctx.insert(personal)
        try ctx.save()

        let undo = UndoManager()
        let changed = PayeeRuleEngine.runAllRules(in: ctx, undoManager: undo)
        XCTAssertEqual(changed, 1, "only the unreviewed entry should be changed")
        XCTAssertEqual(unreviewed.business?.uuid, sfe.uuid)
        XCTAssertEqual(unreviewed.taxLine, .office)
        XCTAssertEqual(unreviewed.tags, [tag.uuid])

        // Existing reviewed entries untouched
        XCTAssertEqual(reviewed.business?.uuid, sax.uuid)
        XCTAssertEqual(reviewed.taxLine, .supplies)
        XCTAssertTrue(personal.isPersonal)
        XCTAssertNil(personal.business)

        // Undo rolls back the batch cleanly
        undo.undo()
        XCTAssertNil(unreviewed.business)
        XCTAssertNil(unreviewed.taxLine)
        XCTAssertTrue(unreviewed.tags.isEmpty)

        // Bank import automatically applies enabled rules to newly imported rows
        let row = BankRow(date: Day.date(year: 2026, month: 3, day: 1), amountCents: -59_99,
                          description: "ADOBE CREATIVE CLOUD")
        let stmt = BankStatement(format: .generic, rows: [row], hints: [], isCard: false)
        let importer = BankImporter(context: ctx)
        let plans = importer.plan([(URL(fileURLWithPath: "/tmp/test.csv"), stmt)], into: checking)
        try importer.apply(plans, to: checking)

        let imported = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Entry>()).first { $0.date == Day.date(year: 2026, month: 3, day: 1) })
        XCTAssertEqual(imported.business?.uuid, sfe.uuid)
        XCTAssertEqual(imported.taxLine, .office)
        XCTAssertEqual(imported.tags, [tag.uuid])
    }

    func testApplyToUnreviewedSamePayeeAndSaveRule() throws {
        let biz = Business(name: "Sax"); ctx.insert(biz)
        let card = Account(name: "Visa", kind: .creditCard); ctx.insert(card)
        let p = Payee(name: "Sweetwater"); ctx.insert(p)

        let e1 = Entry(account: card, date: Day.date(year: 2026, month: 1, day: 10), amountCents: -80_00)
        e1.payee = p; e1.business = biz; e1.taxLine = .supplies; e1.businessPercent = 75
        let e2 = Entry(account: card, date: Day.date(year: 2026, month: 2, day: 10), amountCents: -45_00)
        e2.payee = p
        let e3 = Entry(account: card, date: Day.date(year: 2026, month: 3, day: 10), amountCents: -20_00)
        e3.payee = p; e3.isPersonal = true
        for e in [e1, e2, e3] { ctx.insert(e) }
        try ctx.save()

        let undo = UndoManager()
        let count = PayeeRuleEngine.applyToUnreviewedSamePayee(from: e1, in: ctx, undoManager: undo)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(e2.business?.uuid, biz.uuid)
        XCTAssertEqual(e2.taxLine, .supplies)
        XCTAssertEqual(e2.businessPercent, 75)
        XCTAssertTrue(e3.isPersonal, "already-personal entry is preserved")

        undo.undo()
        XCTAssertNil(e2.business)

        let saved = try XCTUnwrap(PayeeRuleEngine.saveRule(from: e1, in: ctx))
        XCTAssertEqual(saved.payeePattern, "Sweetwater")
        XCTAssertEqual(saved.businessUUID, biz.uuid)
        XCTAssertEqual(saved.taxLine, .supplies)
        XCTAssertEqual(saved.businessPercent, 75)
    }

    func testTaxPrepAuditFindingsMatrixAndAccountantPackageExport() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TaxPrepTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let sfe = Business(name: "Sir Force Experience")
        sfe.ein = "12-3456789"
        ctx.insert(sfe)

        let card = Account(name: "Chase Visa", kind: .creditCard)
        ctx.insert(card)

        // Starter NY / State tax tags
        let addedTags = StateTaxTags.ensureStarterTags(in: ctx)
        XCTAssertEqual(addedTags, StateTaxTags.starterDefs.count)
        XCTAssertEqual(StateTaxTags.ensureStarterTags(in: ctx), 0, "idempotent")
        let allTags = try ctx.fetch(FetchDescriptor<Tag>())
        let nySales = try XCTUnwrap(allTags.first { $0.name == "NY Sales Tax" })
        let stateIDs = StateTaxTags.suggestedStateTagIDs(in: allTags)
        XCTAssertTrue(stateIDs.contains(nySales.uuid))

        let mealsCat = MacMoney.Category(name: "Meals", kind: .expense)
        mealsCat.scheduleCLine = TaxLine.meals.rawValue
        let gearCat = MacMoney.Category(name: "Equipment", kind: .expense)
        gearCat.scheduleCLine = TaxLine.supplies.rawValue
        ctx.insert(mealsCat); ctx.insert(gearCat)

        let restaurant = Payee(name: "Diner"); ctx.insert(restaurant)
        let vendor = Payee(name: "Audio Pro"); ctx.insert(vendor)
        let nyDept = Payee(name: "NYS Dept of Tax"); ctx.insert(nyDept)

        // 1. Meal missing memo/purpose -> info finding
        let meal = Entry(account: card, date: Day.date(year: 2026, month: 4, day: 1), amountCents: -60_00)
        meal.payee = restaurant; meal.category = mealsCat; meal.business = sfe
        ctx.insert(meal)

        // 2. >= $2,500 expense -> warning finding
        let big = Entry(account: card, date: Day.date(year: 2026, month: 5, day: 1), amountCents: -3000_00)
        big.payee = vendor; big.category = gearCat; big.business = sfe
        ctx.insert(big)

        // 3. Business transaction missing Schedule C line -> problem finding
        let missingLine = Entry(account: card, date: Day.date(year: 2026, month: 5, day: 2), amountCents: -45_00)
        missingLine.payee = vendor; missingLine.business = sfe
        ctx.insert(missingLine)

        // 4. Duplicate-looking transactions (same account, date, payee, amount)
        let dup1 = Entry(account: card, date: Day.date(year: 2026, month: 6, day: 1), amountCents: -25_00)
        dup1.payee = restaurant; dup1.isPersonal = true
        let dup2 = Entry(account: card, date: Day.date(year: 2026, month: 6, day: 1), amountCents: -25_00)
        dup2.payee = restaurant; dup2.isPersonal = true
        ctx.insert(dup1); ctx.insert(dup2)

        // 5. Unreviewed transaction in mixed account
        let unreviewed = Entry(account: card, date: Day.date(year: 2026, month: 6, day: 5), amountCents: -15_00)
        unreviewed.payee = vendor
        ctx.insert(unreviewed)

        // 6. State-tax tagged entry (NY Sales Tax)
        let nyRemit = Entry(account: card, date: Day.date(year: 2026, month: 6, day: 20), amountCents: -320_00)
        nyRemit.payee = nyDept; nyRemit.isPersonal = true; nyRemit.tags = [nySales.uuid]
        ctx.insert(nyRemit)

        // 7. Unlinked business purchase with receipt attachment
        let receipt = dir.appendingPathComponent("cable-receipt.pdf")
        try Data("pdf".utf8).write(to: receipt)
        let p = Purchase(vendor: "Amazon", date: Day.date(year: 2026, month: 7, day: 1))
        ctx.insert(p)
        let pi = PurchaseItem(name: "Stage Cable", amountCents: 50_00)
        pi.assignment = .business(sfe.uuid); pi.taxLine = .supplies
        ctx.insert(pi); pi.purchase = p
        ReceiptFiles.attach([receipt], to: [pi], context: ctx)

        try ctx.save()

        let range = Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31)
        let audit = TaxPrepAudit.run(range: range, business: nil, context: ctx)

        XCTAssertEqual(audit.accounts.count, 1)
        XCTAssertEqual(audit.accounts[0].unreviewed, 1)
        XCTAssertEqual(audit.accounts[0].missingLineCount, 1)
        XCTAssertTrue(audit.findings.contains { $0.title.contains("missing a Schedule C line") })
        XCTAssertTrue(audit.findings.contains { $0.title.contains("$2,500") })
        XCTAssertTrue(audit.findings.contains { $0.title.contains("Meals or travel") })
        XCTAssertTrue(audit.findings.contains { $0.title.contains("Possible duplicate") })
        XCTAssertTrue(audit.findings.contains { $0.title.contains("Unreviewed transactions") })
        XCTAssertTrue(audit.findings.contains { $0.title.contains("Unlinked business purchases") })
        XCTAssertFalse(audit.matrix.isEmpty)

        // Export full Accountant Package (CSVs + PDF + State Tax Items)
        let pkgDir = dir.appendingPathComponent("AccountantPackage", isDirectory: true)
        let files = try AccountantExporter.exportPackage(
            for: [sfe], range: range, stateTagIDs: stateIDs, context: ctx, to: pkgDir
        )
        let names = Set(files.map(\.lastPathComponent))
        XCTAssertTrue(names.contains("00-Accountant-Summary.pdf"))
        XCTAssertTrue(names.contains("01-Schedule-C.csv"))
        XCTAssertTrue(names.contains("02-Profit-and-Loss.csv"))
        XCTAssertTrue(names.contains("03-Transactions-and-Purchases-Detail.csv"))
        XCTAssertTrue(names.contains("06-State-Tax-Items.csv"))

        let pdfData = try Data(contentsOf: pkgDir.appendingPathComponent("00-Accountant-Summary.pdf"))
        XCTAssertTrue(pdfData.starts(with: Data("%PDF-".utf8)), "valid PDF generated")

        let detailCSV = try String(contentsOf: pkgDir.appendingPathComponent("03-Transactions-and-Purchases-Detail.csv"), encoding: .utf8)
        XCTAssertTrue(detailCSV.contains("cable-receipt.pdf"), "receipt filename included in accountant detail CSV")

        let stateCSV = try String(contentsOf: pkgDir.appendingPathComponent("06-State-Tax-Items.csv"), encoding: .utf8)
        XCTAssertTrue(stateCSV.contains("NY Sales Tax"))
        XCTAssertTrue(stateCSV.contains("NYS Dept of Tax"))
    }
}
