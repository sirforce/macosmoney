import XCTest
import SwiftData
@testable import MacMoney

@MainActor
final class AssetImportTests: XCTestCase {
    private var ctx: ModelContext!
    private var biz: Business!

    override func setUpWithError() throws {
        ctx = ModelContext(try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        biz = Business(name: "Studio")
        ctx.insert(biz)
        try ctx.save()
    }

    private let csv = """
    Asset,Placed in Service,Cost,Method,Prior Depreciation,2025,2026 est,Notes
    Camera,4/15/2023,"3,000.00",5-yr MACRS,1560,576,345.60,From the schedule
    Light,2024-08-22,500,7-yr MACRS,71,123,88,
    Light,2024-08-22,500,7-yr MACRS,71,123,88,
    """

    private func year(_ y: Int) -> ClosedRange<Date> { Day.date(year: y, month: 1, day: 1)...Day.date(year: y, month: 12, day: 31) }

    func testImportsHistoryAndIsSafeToRepeat() throws {
        let plan = AssetImport(csv: csv)
        XCTAssertEqual(plan.problems, [])
        XCTAssertEqual(plan.years, [2025, 2026])
        XCTAssertEqual(plan.estimatedYears, [2026])
        XCTAssertEqual(plan.total(2025), 822_00)

        var r = try plan.apply(to: biz, in: ctx)
        XCTAssertEqual([r.added, r.updated], [3, 0], "two identical items stay two")
        let camera = try XCTUnwrap(Asset.all(for: biz, in: ctx).first { $0.name == "Camera" })
        XCTAssertEqual(camera.placedInService, Day.date(year: 2023, month: 4, day: 15))
        XCTAssertEqual(camera.costCents, 3_000_00)
        XCTAssertEqual(camera.priorDepreciationCents, 1_560_00)
        XCTAssertEqual(camera.yearAmounts, [2025: 576_00, 2026: 345_60])
        XCTAssertEqual(camera.estimatedYears, [2026])

        camera.notes = "My own note"
        r = try plan.apply(to: biz, in: ctx)
        XCTAssertEqual([r.added, r.updated], [0, 3])
        XCTAssertEqual(Asset.all(for: biz, in: ctx).count, 3)
        XCTAssertEqual(camera.notes, "My own note")
        XCTAssertEqual(ScheduleCReport(business: biz, range: year(2025), context: ctx).cents(.depreciation), 822_00)
    }

    func testFiledFiguresReplaceEstimatesWithoutCountingPriorYearsTwice() throws {
        try AssetImport(csv: csv).apply(to: biz, in: ctx)
        let next = AssetImport(csv: "Asset,Placed in Service,Cost,Prior Depreciation,2026\nCamera,2023-04-15,3000,2136,350\n")
        XCTAssertEqual(next.problems, [])
        try next.apply(to: biz, in: ctx)
        let camera = try XCTUnwrap(Asset.all(for: biz, in: ctx).first { $0.name == "Camera" })
        XCTAssertEqual(camera.priorDepreciationCents, 1_560_00, "2025 is already listed on its own")
        XCTAssertEqual(camera.yearAmounts, [2025: 576_00, 2026: 350_00])
        XCTAssertEqual(camera.estimatedYears, [])
        XCTAssertEqual(camera.depreciatedCents(), 2_486_00)
    }

    func testUnreadableCellsStopTheImport() throws {
        let plan = AssetImport(csv: """
        Asset,Placed in Service,Cost,2025,Bonus
        Desk,2024-02-30,100,5,
        Lamp,2024-01-05,about 40,5,
        ,2024-01-05,40,5,
        Chair,2024-01-05,1,200,5,
        """)
        XCTAssertEqual(plan.problems.count, 5, plan.problems.joined(separator: "\n"))
        try plan.apply(to: biz, in: ctx)
        XCTAssertTrue(Asset.all(for: biz, in: ctx).isEmpty)
        XCTAssertFalse(AssetImport(csv: "Name,Price\nA,1\n").problems.isEmpty)
        XCTAssertFalse(AssetImport(csv: "").problems.isEmpty)
        XCTAssertEqual(AssetImport(csv: AssetImport.template).problems, [])
    }

    func testEstimatesAndOverDepreciationAreFlagged() throws {
        try AssetImport(csv: csv).apply(to: biz, in: ctx)
        let over = Asset(name: "Mixer")
        over.businessUUID = biz.uuid
        over.costCents = 1_000_00
        over.priorDepreciationCents = 1_000_00
        over.yearAmounts = [2025: 286_00]
        ctx.insert(over)
        try ctx.save()

        let y2025 = TaxPrepAudit.run(range: year(2025), business: biz, context: ctx).findings
        XCTAssertEqual(y2025.first { $0.title.contains("beyond their cost") }?.totalCents, 286_00)
        XCTAssertFalse(y2025.contains { $0.title.contains("estimate") })
        let y2026 = TaxPrepAudit.run(range: year(2026), business: nil, context: ctx).findings
        XCTAssertEqual(y2026.first { $0.title.contains("estimate") }?.count, 3)
        let report = ScheduleCReport(business: biz, range: year(2026), context: ctx)
        XCTAssertTrue(report.csv().contains("5-yr MACRS (estimate)"))
    }

    /// Optional: checks your own file with the real reader, without touching the app's data.
    func testRealAssetFile() throws {
        guard let path = ProcessInfo.processInfo.environment["MACMONEY_ASSETS_CSV"] else {
            throw XCTSkip("Set TEST_RUNNER_MACMONEY_ASSETS_CSV to an asset CSV to run")
        }
        let plan = AssetImport(csv: try String(contentsOfFile: path, encoding: .utf8))
        XCTAssertEqual(plan.problems, [])
        let r = try plan.apply(to: biz, in: ctx)
        XCTAssertEqual(r.added, plan.rows.count)
        print("ASSETS \(r.added) rows, over cost: \(plan.rows.filter { $0.remainingCents < 0 }.count)")
        for y in plan.years { print("ASSETS \(y): \(Cents.string(plan.total(y)))\(plan.estimatedYears.contains(y) ? " (estimate)" : "")") }
    }
}
