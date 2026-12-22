import XCTest
import SwiftData
@testable import MacMoney

@MainActor
final class TagAndMultiBusinessTests: XCTestCase {
    private var ctx: ModelContext!

    override func setUpWithError() throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        ctx = ModelContext(container)
    }

    func testTagCRUDMergeDeleteAndFiltering() throws {
        let t1 = try XCTUnwrap(TagStore.findOrCreate(named: "Tour 2026", color: .purple, in: ctx))
        t1.notes = "Spring dates"
        let dup = try XCTUnwrap(TagStore.findOrCreate(named: "tour 2026", in: ctx))
        XCTAssertEqual(t1.uuid, dup.uuid, "case-insensitive dedup")
        let t2 = try XCTUnwrap(TagStore.findOrCreate(named: "Studio", color: .teal, in: ctx))
        let t3 = try XCTUnwrap(TagStore.findOrCreate(named: "Album", color: .orange, in: ctx))

        let acct = Account(name: "Checking"); ctx.insert(acct)
        let e1 = Entry(account: acct, date: Day.today, amountCents: -5000); ctx.insert(e1)
        e1.tags = [t1.uuid, t2.uuid]
        let e2 = Entry(account: acct, date: Day.today, amountCents: -2000); ctx.insert(e2)
        e2.tags = [t2.uuid]
        let e3 = Entry(account: acct, date: Day.today, amountCents: -1000); ctx.insert(e3)

        let p = Purchase(vendor: "Amazon", date: Day.today); ctx.insert(p)
        let pi = PurchaseItem(name: "Mic Cable", amountCents: 2500); ctx.insert(pi); pi.purchase = p
        pi.tags = [t1.uuid]
        try ctx.save()

        // Filter modes: Any, All, Untagged
        var anyFilter = TagFilter(mode: .any, tagIDs: [t1.uuid, t3.uuid])
        XCTAssertTrue(anyFilter.matches(e1.tags))
        XCTAssertFalse(anyFilter.matches(e2.tags))
        XCTAssertFalse(anyFilter.matches(e3.tags))

        let allFilter = TagFilter(mode: .all, tagIDs: [t1.uuid, t2.uuid])
        XCTAssertTrue(allFilter.matches(e1.tags))
        XCTAssertFalse(allFilter.matches(e2.tags))

        let untaggedFilter = TagFilter(mode: .untagged)
        XCTAssertFalse(untaggedFilter.matches(e1.tags))
        XCTAssertTrue(untaggedFilter.matches(e3.tags))

        anyFilter.clear()
        XCTAssertFalse(anyFilter.isActive)
        XCTAssertTrue(anyFilter.matches(e3.tags))

        // Sorting: alphabetical by sorted tag list, untagged last
        XCTAssertTrue(TagCodec.compare(["Album", "Studio"], ["Studio"]))
        XCTAssertTrue(TagCodec.compare(["Studio"], []))
        XCTAssertFalse(TagCodec.compare([], ["Album"]))

        // Merge t1 into t3
        TagStore.merge(t1, into: t3, in: ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Tag>()), 2)
        XCTAssertEqual(e1.tags, [t3.uuid, t2.uuid])
        XCTAssertEqual(pi.tags, [t3.uuid])
        XCTAssertEqual(t3.notes, "Spring dates", "notes carried over when destination had none")

        // Delete t2
        TagStore.delete(t2, in: ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Tag>()), 1)
        XCTAssertEqual(e1.tags, [t3.uuid])
        XCTAssertTrue(e2.tags.isEmpty)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Entry>()), 3, "entries themselves are preserved")
    }

    func testEntryUndoPreservesTags() throws {
        let acct = Account(name: "Card", kind: .creditCard); ctx.insert(acct)
        let e = Entry(account: acct, date: Day.today, amountCents: -4200); ctx.insert(e)
        let tag = try XCTUnwrap(TagStore.findOrCreate(named: "Gear", color: .blue, in: ctx))
        try ctx.save()

        let undo = UndoManager()
        EntryUndo.change("Add Tag", e, context: ctx, undoManager: undo) { $0.tags = [tag.uuid] }
        XCTAssertEqual(e.tags, [tag.uuid])

        undo.undo()
        XCTAssertTrue(e.tags.isEmpty)

        undo.redo()
        XCTAssertEqual(e.tags, [tag.uuid])
    }

    func testTaggedBulkEditChangesMixedSelectionWithOneUndo() throws {
        let biz = Business(name: "Studio"); ctx.insert(biz)
        let acct = Account(name: "Card", kind: .creditCard); ctx.insert(acct)
        let savings = Account(name: "Savings"); ctx.insert(savings)
        let e = Entry(account: acct, date: Day.today, amountCents: -2000); ctx.insert(e)
        let transfer = Entry(account: acct, date: Day.today, amountCents: -900); ctx.insert(transfer)
        transfer.transferAccount = savings
        let p = Purchase(vendor: "Shop", date: Day.today); ctx.insert(p)
        let bare = PurchaseItem(name: "Cable", amountCents: 2500); ctx.insert(bare); bare.purchase = p
        let lined = PurchaseItem(name: "Ad", amountCents: 1500); ctx.insert(lined); lined.purchase = p
        lined.taxLine = .advertising
        let category = MacMoney.Category(name: "Music"); ctx.insert(category)
        try ctx.save()

        let undo = UndoManager()
        let edit = TaggedBulkEdit(entries: [e, transfer], items: [bare, lined], context: ctx, undoManager: undo)

        edit.setBusiness(biz)
        XCTAssertEqual(e.business?.uuid, biz.uuid)
        XCTAssertNil(e.taxLine, "transactions keep using their category's line")
        XCTAssertEqual(bare.businessUUID, biz.uuid)
        XCTAssertEqual(bare.taxLine, .supplies, "a missing line is suggested, as in Purchases")
        XCTAssertEqual(lined.taxLine, .advertising, "a line already chosen is kept")

        undo.undo()
        XCTAssertNil(e.business)
        XCTAssertNil(bare.businessUUID)
        XCTAssertNil(bare.taxLine)
        XCTAssertFalse(undo.canUndo, "transactions and items share one undo step")
        undo.redo()
        XCTAssertEqual(e.business?.uuid, biz.uuid)
        XCTAssertEqual(bare.businessUUID, biz.uuid)

        edit.setTaxLine(.office)
        XCTAssertEqual([e.taxLine, bare.taxLine, lined.taxLine], [.office, .office, .office])
        edit.setPersonal()
        XCTAssertTrue(e.isPersonal && bare.isPersonal && e.business == nil && bare.businessUUID == nil)
        edit.clearBusiness()
        XCTAssertTrue(!e.isPersonal && bare.tag == .untagged)

        edit.setCategory(category)
        XCTAssertEqual(e.category?.name, "Music")
        XCTAssertNil(transfer.category, "transfers don't take a category")
    }

    func testTaggedBulkEditUndoesItemsAloneAndSkipsReadOnlyAccounts() throws {
        let biz = Business(name: "Studio"); ctx.insert(biz)
        let closed = Account(name: "Old Card", kind: .creditCard); ctx.insert(closed)
        closed.isClosed = true
        let old = Entry(account: closed, date: Day.today, amountCents: -700); ctx.insert(old)
        let p = Purchase(vendor: "Shop", date: Day.today); ctx.insert(p)
        let item = PurchaseItem(name: "Strings", amountCents: 1200); ctx.insert(item); item.purchase = p
        try ctx.save()
        XCTAssertTrue(closed.isReadOnly)

        let undo = UndoManager()
        let edit = TaggedBulkEdit(entries: [old], items: [item], context: ctx, undoManager: undo)
        XCTAssertEqual(edit.count, 1)
        edit.setBusiness(biz)
        XCTAssertNil(old.business)
        XCTAssertEqual(item.businessUUID, biz.uuid)
        undo.undo()
        XCTAssertEqual(item.tag, .untagged)
    }

    func testMultiBusinessPurchaseItemsScheduleCAndLinkedChargeDate() throws {
        let sax = Business(name: "Sax")
        let sfe = Business(name: "Sir Force Experience")
        ctx.insert(sax); ctx.insert(sfe)

        let personalCard = Account(name: "Personal Visa", kind: .creditCard)
        let bizCard = Account(name: "Sax Card", kind: .creditCard)
        bizCard.business = sax
        ctx.insert(personalCard); ctx.insert(bizCard)

        let suppliesCat = MacMoney.Category(name: "Supplies", kind: .expense)
        suppliesCat.scheduleCLine = TaxLine.supplies.rawValue
        ctx.insert(suppliesCat)

        let tagStudio = try XCTUnwrap(TagStore.findOrCreate(named: "Studio", color: .blue, in: ctx))
        let tagTour = try XCTUnwrap(TagStore.findOrCreate(named: "Tour", color: .green, in: ctx))

        // Order placed Dec 30, 2025, but linked charge posted Jan 2, 2026 -> Schedule C uses linked charge date (2026)!
        let linkedCharge = Entry(account: bizCard, date: Day.date(year: 2026, month: 1, day: 2), amountCents: -250_00)
        linkedCharge.category = suppliesCat
        ctx.insert(linkedCharge)

        let mixedOrder = Purchase(vendor: "Amazon", date: Day.date(year: 2025, month: 12, day: 30))
        mixedOrder.shipDate = Day.date(year: 2025, month: 12, day: 31)
        mixedOrder.entryUUID = linkedCharge.uuid
        ctx.insert(mixedOrder)

        let saxItem = PurchaseItem(name: "Reeds", amountCents: 100_00)
        saxItem.assignment = .business(sax.uuid)
        saxItem.taxLine = .supplies
        saxItem.tags = [tagStudio.uuid]
        ctx.insert(saxItem); saxItem.purchase = mixedOrder

        let sfeItem = PurchaseItem(name: "Band Dinner", amountCents: 100_00)
        sfeItem.assignment = .business(sfe.uuid)
        sfeItem.taxLine = .meals           // 50% deductible
        sfeItem.businessPercent = 80       // 80% business use -> $80 * 50% = $40
        sfeItem.tags = [tagTour.uuid]
        ctx.insert(sfeItem); sfeItem.purchase = mixedOrder

        let personalItem = PurchaseItem(name: "Coffee Mug", amountCents: 50_00)
        personalItem.assignment = .personal
        ctx.insert(personalItem); personalItem.purchase = mixedOrder

        // Returned & hidden items should be excluded; missing tax line should show in needsLine
        let unlinked = Purchase(vendor: "Music Store", date: Day.date(year: 2026, month: 3, day: 10))
        ctx.insert(unlinked)
        let sfeCable = PurchaseItem(name: "XLR Cable", amountCents: 30_00)
        sfeCable.assignment = .business(sfe.uuid)
        sfeCable.taxLine = .supplies
        sfeCable.tags = [tagTour.uuid, tagStudio.uuid]
        let returnedItem = PurchaseItem(name: "Broken Stand", amountCents: 40_00)
        returnedItem.assignment = .business(sfe.uuid)
        returnedItem.taxLine = .supplies
        returnedItem.returned = true
        let noLineItem = PurchaseItem(name: "Mystery Adapter", amountCents: 15_00)
        noLineItem.assignment = .business(sfe.uuid)
        noLineItem.taxLine = nil
        for i in [sfeCable, returnedItem, noLineItem] { ctx.insert(i); i.purchase = unlinked }

        // An unreviewed purchase linked to a business card triggers the unreviewedPurchases warning (and keeps charge counted)
        let unreviewedCharge = Entry(account: bizCard, date: Day.date(year: 2026, month: 4, day: 1), amountCents: -60_00)
        unreviewedCharge.category = suppliesCat
        ctx.insert(unreviewedCharge)
        let unreviewedOrder = Purchase(vendor: "Amazon", date: Day.date(year: 2026, month: 3, day: 31))
        unreviewedOrder.entryUUID = unreviewedCharge.uuid
        ctx.insert(unreviewedOrder)
        let unreviewedItem = PurchaseItem(name: "Pending Thing", amountCents: 60_00)
        ctx.insert(unreviewedItem); unreviewedItem.purchase = unreviewedOrder

        try ctx.save()

        let range2025 = Day.date(year: 2025, month: 1, day: 1)...Day.date(year: 2025, month: 12, day: 31)
        let range2026 = Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31)

        // Linked charge date is in 2026, so 2025 reports are $0!
        XCTAssertEqual(ScheduleCReport(business: sax, range: range2025, context: ctx).totalExpenses, 0)
        XCTAssertEqual(ScheduleCReport(business: sfe, range: range2025, context: ctx).totalExpenses, 0)

        // 2026 Sax: $100 (saxItem replacing the $250 linkedCharge!) + $60 (unreviewedCharge still counted with warning)
        let sax2026 = ScheduleCReport(business: sax, range: range2026, context: ctx)
        XCTAssertEqual(sax2026.cents(.supplies), 160_00, "linked charge replaced by saxItem, unreviewed charge still counted")
        XCTAssertEqual(sax2026.unreviewedPurchases.count, 1)
        XCTAssertEqual(sax2026.unreviewedPurchases.first?.cents, 60_00)

        // 2026 Sir Force Experience: $40 deductible meals + $30 supplies, 1 item missing tax line
        let sfe2026 = ScheduleCReport(business: sfe, range: range2026, context: ctx)
        XCTAssertEqual(sfe2026.cents(.meals), 40_00)
        XCTAssertEqual(sfe2026.cents(.supplies), 30_00)
        XCTAssertEqual(sfe2026.totalExpenses, 70_00)
        XCTAssertEqual(sfe2026.needsLine.count, 1)
        XCTAssertTrue(sfe2026.needsLine.first?.isPurchaseItem == true)
        XCTAssertTrue(sfe2026.csv().contains("Tags"))
        XCTAssertTrue(sfe2026.csv().contains("Tour"))

        // Tag filtering on Schedule C: Match All [Tour, Studio] -> only sfeCable ($30)
        let filteredSFE = ScheduleCReport(
            business: sfe,
            range: range2026,
            context: ctx,
            tagFilter: TagFilter(mode: .all, tagIDs: [tagTour.uuid, tagStudio.uuid])
        )
        XCTAssertEqual(filteredSFE.cents(.supplies), 30_00)
        XCTAssertEqual(filteredSFE.cents(.meals), 0)
        XCTAssertEqual(filteredSFE.needsLine.count, 0)
    }

    func testBusinessArchiveAndDeleteCleanup() throws {
        let sax = Business(name: "Sax")
        let sfe = Business(name: "Sir Force Experience")
        ctx.insert(sax); ctx.insert(sfe)

        let settings = AppSettings.current(in: ctx)
        settings.purchasesBusinessUUID = sax.uuid
        sax.isActive = false
        try ctx.save()

        let all = try ctx.fetch(FetchDescriptor<Business>())
        XCTAssertEqual(all.active.map(\.name), ["Sir Force Experience"])
        XCTAssertEqual(all.archived.map(\.name), ["Sax"])
        XCTAssertEqual(PurchaseSettings.defaultBusiness(in: all, settings: settings)?.uuid, sfe.uuid, "skips inactive business")

        let p = Purchase(vendor: "Store", date: Day.today); ctx.insert(p)
        let item = PurchaseItem(name: "Reed", amountCents: 1000); item.assignment = .business(sax.uuid)
        ctx.insert(item); item.purchase = p
        let asset = Asset(name: "Horn"); asset.businessUUID = sax.uuid; ctx.insert(asset)
        try ctx.save()

        BusinessStore.delete(sax, in: ctx)
        XCTAssertNil(item.businessUUID, "cleared when business is deleted")
        XCTAssertNil(asset.businessUUID, "cleared when business is deleted")
        XCTAssertNil(settings.purchasesBusinessUUID)
    }
}
