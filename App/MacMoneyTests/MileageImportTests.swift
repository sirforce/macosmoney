import XCTest
import SwiftData
@testable import MacMoney

@MainActor
final class MileageImportTests: XCTestCase {
    private var ctx: ModelContext!
    private var biz: Business!

    override func setUpWithError() throws {
        ctx = ModelContext(try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        biz = Business(name: "Studio")
        ctx.insert(biz)
        try ctx.save()
    }

    private func report(_ drives: [String], totals: Bool = true) -> String {
        """
        rates >>>,business $,0.725\r
        \r
        SUMMARY\r
        \r
        VEHICLE,ODOMETER (START OF YEAR),BUSINESS\r
        Car,0,"=SUMIFS(G12:G22, L12:L22, A6, C12:C22, ""Business"")"\r
        \r
        DETAILED LOG\r
        \r
        START_DATE*,END_DATE*,CATEGORY*,START*,STOP*,RATE,MILES*,MILES_VALUE,PARKING,TOLLS,TOTAL,VEHICLE,PURPOSE,NOTES\r
        \(drives.joined(separator: "\r\n"))\r
        \(totals ? "Totals,,,,,,=SUM(G11:G22)\r\n\r\nReport created at MileIQ.com\r\n" : "")
        """
    }

    private let first = [
        #"01/07/2026 17:49,01/07/2026 18:07,Business,Home,"12 Main St, Springfield",0.725,2.8,"=ROUND(PRODUCT(F12, G12), 2)",1.50,2,x,Car,Business,"#,
        "07/08/2026 08:00,07/08/2026 08:30,Business,Office,Client,0.725,10.0,x,0,0,x,Car,Customer Visit,Kickoff",
        "07/08/2026 09:00,07/08/2026 09:10,Personal,Home,Office,0,5.0,x,0,0,x,Car,Commute,",
        "07/09/2026 23:50,07/10/2026 00:20,Personal,Home,Park,0,\"1,004.0\",x,0,0,x,Van,Personal,",
        "07/11/2026 10:00,07/11/2026 10:20,,Home,Shop,0,3.0,x,0,0,x,Car,,",
    ]

    private func trips(_ name: String) throws -> [MileageEntry] {
        try ctx.fetch(FetchDescriptor<Vehicle>()).first { $0.name == name }?.trips?.sorted { $0.date < $1.date } ?? []
    }

    func testReadsMileIQReport() {
        let plan = MileageImport(csv: report(first))
        XCTAssertEqual(plan.problems, [])
        XCTAssertTrue(plan.isComplete)
        XCTAssertEqual(plan.rows.map(\.tenthMiles), [28, 100, 50, 10_040])
        XCTAssertEqual(plan.rows.map(\.kind), [.business, .business, .commuting, .personal])
        XCTAssertEqual(plan.rows.map(\.purpose), ["", "Customer Visit: Kickoff", "Commute", ""])
        XCTAssertEqual(plan.rows[0].endPlace, "12 Main St, Springfield")
        XCTAssertEqual(plan.rows[3].date, Day.date(year: 2026, month: 7, day: 9), "a drive past midnight counts on the day it began")
        XCTAssertEqual(plan.vehicles, ["Car", "Van"])
        XCTAssertEqual(plan.unclassified, 1)
        XCTAssertEqual(plan.withoutPurpose, 1)
        XCTAssertEqual(plan.parkingTollsCents, 3_50)
        XCTAssertFalse(MileageImport(csv: report(first, totals: false)).isComplete)
    }

    func testImportingACorrectedReportUpdatesInsteadOfDuplicating() throws {
        let car = Vehicle(name: "My Car")
        ctx.insert(car)
        car.business = biz
        let typed = MileageEntry(date: Day.date(year: 2026, month: 7, day: 8), tenthMiles: 77, kind: .business, purpose: "By hand")
        ctx.insert(typed)
        typed.vehicle = car
        try ctx.save()

        var plan = MileageImport(csv: report(first))
        var targets = plan.suggestedTargets(in: [car])
        XCTAssertEqual(targets["Car"], .existing(car.persistentModelID))
        XCTAssertEqual(targets["Van"], .new)
        XCTAssertEqual(try plan.apply(to: biz, targets: targets, removeMissing: false, in: ctx), .init(added: 4))
        XCTAssertEqual(try trips("My Car").count, 4)
        XCTAssertEqual(try trips("Van").count, 1)

        targets = plan.suggestedTargets(in: biz.vehicles ?? [])
        XCTAssertEqual(try plan.apply(to: biz, targets: targets, removeMissing: true, in: ctx), .init(unchanged: 4), "the same file changes nothing")

        // Corrected in MileIQ: the first drive is personal, the second moved to the van, the third is gone.
        plan = MileageImport(csv: report([
            first[0].replacingOccurrences(of: "Business,Home", with: "Personal,Home").replacingOccurrences(of: "Car,Business", with: "Car,Personal"),
            first[1].replacingOccurrences(of: ",Car,", with: ",Van,"),
            first[3], first[4],
        ]))
        XCTAssertEqual(plan.missing(from: MileageImport.imported(in: biz)).count, 1)
        XCTAssertEqual(try plan.apply(to: biz, targets: targets, removeMissing: true, in: ctx), .init(updated: 2, unchanged: 1, removed: 1))
        XCTAssertEqual(try trips("My Car").map(\.kind), [.personal, .business])
        XCTAssertEqual(try trips("My Car").last?.purpose, "By hand", "trips typed in are never touched")
        XCTAssertEqual(try trips("Van").map(\.tenthMiles), [100, 10_040])
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<MileageEntry>()), 4)
    }

    func testSkippedVehiclesAndIdenticalTimes() throws {
        let twin = "02/01/2026 08:00,02/01/2026 08:10,Business,A,B,0.725,1.0,x,0,0,x,Car,Errand,"
        let plan = MileageImport(csv: report([twin, twin, first[3]]))
        let r = try plan.apply(to: biz, targets: ["Car": .new, "Van": .skip], removeMissing: false, in: ctx)
        XCTAssertEqual(r, .init(added: 2))
        XCTAssertEqual(biz.vehicles?.map(\.name), ["Car"])
        XCTAssertEqual(Set(try trips("Car").map(\.sourceKey)).count, 2)
    }

    func testReportsProblemsAndImportsNothing() throws {
        XCTAssertEqual(MileageImport(csv: "Date,Amount\n1/1/2026,5\n").problems.count, 1)
        XCTAssertTrue(MileageImport(csv: report([]).replacingOccurrences(of: ",MILES*", with: ",KILOMETERS*")).problems[0].contains("kilometers"))
        XCTAssertTrue(MileageImport(csv: report([first[4]])).problems[0].contains("classified"))
        let bad = MileageImport(csv: report([first[0], "02/30/2026 08:00,,Business,,,,1,,,,,Car,,", "02/03/2026 08:00,,Business,,,,=G1,,,,,Car,,", "02/04/2026 08:00,,Other,,,,1,,,,,Car,,"]))
        XCTAssertEqual(bad.problems.count, 3)
        XCTAssertEqual(try bad.apply(to: biz, targets: ["Car": .new], removeMissing: true, in: ctx), .init())
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Vehicle>()), 0)
    }

    func testMidYearRateChange() throws {
        let settings = AppSettings()
        ctx.insert(settings)
        func rate(_ y: Int, _ m: Int, _ d: Int) -> Double? { MileageRates(settings).cents(on: Day.date(year: y, month: m, day: d)) }
        XCTAssertEqual(rate(2026, 6, 30), 72.5)
        XCTAssertEqual(rate(2026, 7, 1), 76)
        XCTAssertEqual(rate(2022, 12, 31), 62.5)
        XCTAssertEqual(rate(2025, 12, 31), 70)
        settings.mileageRates = [2026: 72.5]   // saved by an earlier version, before July's change
        XCTAssertEqual(rate(2026, 7, 1), 76)
        settings.mileageRates = [2026: 74]
        XCTAssertEqual(rate(2026, 7, 1), 74, "a blended rate covers the whole year")
        settings.lateMileageRates = [2026: 75]
        XCTAssertEqual(rate(2026, 7, 1), 75)
        settings.mileageRates = [:]
        settings.lateMileageRates = [:]

        let plan = MileageImport(csv: report(first))
        try plan.apply(to: biz, targets: ["Car": .new, "Van": .new], removeMissing: false, in: ctx)
        let r = ScheduleCReport(business: biz, range: Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31), context: ctx)
        XCTAssertEqual(r.vehicles.first { $0.name == "Car" }?.standardMileageCents, 2_03 + 7_60)
    }

    func testDeletingAVehicleKeepsItsCostsInTheBusiness() throws {
        let plan = MileageImport(csv: report(first))
        try plan.apply(to: biz, targets: ["Car": .new, "Van": .new], removeMissing: false, in: ctx)
        let car = try XCTUnwrap(biz.vehicles?.first { $0.name == "Car" })
        let card = Account(name: "Card", kind: .creditCard)
        ctx.insert(card)
        func cost(_ personal: Bool) -> Entry {
            let e = Entry(account: card, date: Day.date(year: 2026, month: 3, day: 1), amountCents: -40_00)
            ctx.insert(e)
            e.vehicle = car
            e.vehicleExpense = .fuel
            e.isPersonal = personal
            return e
        }
        let fuel = cost(false), mine = cost(true)
        try ctx.save()
        XCTAssertEqual(fuel.effectiveBusiness?.uuid, biz.uuid)

        let undo = UndoManager()
        EntryUndo.change("Flag", fuel, context: ctx, undoManager: undo) { $0.isFlagged = true }
        try car.delete(from: ctx)
        XCTAssertEqual(biz.vehicles?.map(\.name), ["Van"])
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<MileageEntry>()), 1, "only the van's drive is left")
        XCTAssertEqual(fuel.effectiveBusiness?.uuid, biz.uuid, "it had its business only through the vehicle")
        XCTAssertNil(fuel.vehicle)
        XCTAssertNil(fuel.vehicleExpense)
        XCTAssertNil(mine.business)
        let r = ScheduleCReport(business: biz, range: Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31), context: ctx)
        XCTAssertEqual(r.needsLine.map(\.cents), [40_00])

        undo.undo()   // an edit from before the vehicle was deleted
        XCTAssertFalse(fuel.isFlagged)
        XCTAssertNil(fuel.vehicle)
        XCTAssertNil(fuel.vehicleExpense)
        XCTAssertEqual(fuel.effectiveBusiness?.uuid, biz.uuid)
    }

    /// Reads a real report without saving anything: TEST_RUNNER_MACMONEY_MILEIQ_CSV=<path>.
    func testRealMileIQFile() throws {
        guard let path = ProcessInfo.processInfo.environment["MACMONEY_MILEIQ_CSV"] else { throw XCTSkip("no file given") }
        let plan = MileageImport(csv: String(decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self))
        XCTAssertEqual(plan.problems, [])
        XCTAssertTrue(plan.isComplete)
        let targets = plan.suggestedTargets(in: [])
        let r = try plan.apply(to: biz, targets: targets, removeMissing: false, in: ctx)
        XCTAssertEqual(r.added, plan.rows.count)
        XCTAssertEqual(try plan.apply(to: biz, targets: plan.suggestedTargets(in: biz.vehicles ?? []), removeMissing: true, in: ctx).unchanged, plan.rows.count)
        let business = plan.rows.filter { $0.kind == .business }.reduce(0) { $0 + $1.tenthMiles }
        print("MILEIQ drives \(plan.rows.count), business \(MileageImport.miles(business)) mi, vehicles \(plan.vehicles.count), unclassified \(plan.unclassified), no purpose \(plan.withoutPurpose)")
        let rates = MileageRates(AppSettings.current(in: ctx))
        print("MILEIQ value", plan.rows.filter { $0.kind == .business }.reduce(0) { $0 + (rates.value(tenthMiles: $1.tenthMiles, on: $1.date) ?? 0) })
    }
}
