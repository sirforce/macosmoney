import XCTest
import SwiftData
import SQLite3
@testable import MacMoney

@MainActor
final class BackupTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("MacMoneyBackupTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults.standard.removeObject(forKey: Backup.Key.pendingRestore)
        UserDefaults.standard.removeObject(forKey: Backup.Key.lastRestoreResult)
    }

    /// Opens a store at `url`, runs `body`, saves, and lets the container go before returning.
    private func withStore(_ url: URL, _ body: (ModelContext) throws -> Void) throws {
        let config = ModelConfiguration("Test", schema: Schema(Schema1.models), url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: config)
        let ctx = ModelContext(container)
        try body(ctx)
        try ctx.save()
    }

    private func entryCount(_ url: URL) throws -> Int {
        var n = 0
        try withStore(url) { n = try $0.fetchCount(FetchDescriptor<Entry>()) }
        return n
    }

    /// Everything MacMoney adds on top of Money (settings, purchases, receipts by reference, a
    /// postponed Balance Account session, the sidebar order) comes back from a backup.
    func testRestoreBringsBackAppData() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        let receipt = dir.appendingPathComponent("receipt.pdf")
        try Data("r".utf8).write(to: receipt)
        let businessID = UUID()
        let statement = Statement(date: Day.date(year: 2026, month: 9, day: 30), endingCents: 12_345)
        let empty = UserDefaults(suiteName: "MacMoneyBackupTests-\(UUID().uuidString)")!
        try withStore(store) { ctx in
            let s = AppSettings.current(in: ctx, defaults: empty)
            s.mileageRates = [2026: 72.5]
            s.purchasesReviewFrom = Day.date(year: 2026, month: 7, day: 1)
            s.purchasesBusinessUUID = businessID
            let a = Account(name: "Card", kind: .creditCard); ctx.insert(a)
            a.sidebarOrder = 3
            Reconciler.postpone(statement, for: a)
            let p = Purchase(vendor: "Music Store", date: Day.today); ctx.insert(p)
            p.link = "example.com/orders/1"
            let i = PurchaseItem(name: "Cable", amountCents: 999); ctx.insert(i); i.purchase = p
            i.notes = "for the studio"
            i.businessUUID = businessID
            ReceiptFiles.attach([receipt], to: [i], context: ctx)
        }
        let backup = try Backup.make(.manual, store: store, folder: folder, encryption: .none)

        // Lose it all, then restore.
        try FileManager.default.removeItem(at: store)
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: store.path + suffix) }
        try withStore(store) { ctx in XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Purchase>()), 0) }
        try Backup.scheduleRestore(from: backup)
        _ = Backup.applyPendingRestore(store: store, folder: folder, encryption: .none)

        try withStore(store) { ctx in
            let s = AppSettings.current(in: ctx, defaults: empty)
            XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<AppSettings>()), 1)
            XCTAssertEqual(MileageRates.all(s)[2026], 72.5)
            XCTAssertEqual(MileageRates.all(s)[2025], 70, "built-in rates still there")
            XCTAssertEqual(s.reviewFrom, Day.date(year: 2026, month: 7, day: 1))
            XCTAssertEqual(s.purchasesBusinessUUID, businessID)
            let a = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Account>()).first)
            XCTAssertEqual(a.sidebarOrder, 3)
            XCTAssertEqual(Reconciler.pending(for: a), statement)
            let i = try XCTUnwrap(try ctx.fetch(FetchDescriptor<PurchaseItem>()).first)
            XCTAssertEqual(i.notes, "for the studio")
            XCTAssertEqual(i.businessUUID, businessID)
            XCTAssertEqual(i.purchase?.link, "example.com/orders/1")
            XCTAssertEqual(i.files?.first?.locate()?.lastPathComponent, "receipt.pdf", "the receipt is found again")
        }
    }

    func testSettingsMoveInFromPreferencesOnce() throws {
        let defaults = UserDefaults(suiteName: "MacMoneySettingsTests-\(UUID().uuidString)")!
        let business = UUID()
        defaults.set(try JSONEncoder().encode([2026: 72.5]), forKey: AppSettings.legacyKeys.mileage)
        defaults.set(Day.date(year: 2026, month: 3, day: 1), forKey: AppSettings.legacyKeys.reviewFrom)
        defaults.set(business.uuidString, forKey: AppSettings.legacyKeys.business)
        try withStore(dir.appendingPathComponent("Settings.store")) { ctx in
            let s = AppSettings.current(in: ctx, defaults: defaults)
            XCTAssertEqual(s.mileageRates, [2026: 72.5])
            XCTAssertEqual(s.reviewFrom, Day.date(year: 2026, month: 3, day: 1))
            XCTAssertEqual(s.purchasesBusinessUUID, business)
            XCTAssertNil(defaults.object(forKey: AppSettings.legacyKeys.mileage), "moved, not copied")
            XCTAssertTrue(AppSettings.current(in: ctx, defaults: defaults) === s, "one record")
        }
    }

    func testBackupAndRestoreRoundTrip() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        try withStore(store) { ctx in
            let a = Account(name: "Checking"); ctx.insert(a)
            for i in 0..<3 { ctx.insert(Entry(account: a, date: Day.today, amountCents: -100 * (i + 1))) }
        }

        let backup = try Backup.make(.manual, store: store, folder: folder, encryption: .none)
        XCTAssertEqual(try Backup.integrityCheck(backup), ["ok"])
        XCTAssertEqual(try entryCount(backup), 3)

        // Change the live data after the backup…
        try withStore(store) { ctx in
            for e in try ctx.fetch(FetchDescriptor<Entry>()) { ctx.delete(e) }
        }
        XCTAssertEqual(try entryCount(store), 0)

        // …then restore the way the app does on relaunch.
        try Backup.scheduleRestore(from: backup)
        let msg = Backup.applyPendingRestore(store: store, folder: folder, encryption: .none)
        XCTAssertTrue(msg?.hasPrefix("Restored") ?? false, msg ?? "nil")
        XCTAssertEqual(try entryCount(store), 3)

        // The pre-restore state was kept, so the restore can be undone.
        let safety = Backup.list(in: folder).first { $0.reason == .beforeRestore }
        XCTAssertNotNil(safety)
        XCTAssertEqual(try entryCount(safety!.url), 0)
        XCTAssertNil(UserDefaults.standard.string(forKey: Backup.Key.pendingRestore))
    }

    func testPruneKeepsNewestAutomaticAndAllManual() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        try withStore(store) { $0.insert(Account(name: "A")) }
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        try Backup.make(.manual, store: store, folder: folder, keep: 3, now: base, encryption: .none)
        for i in 1...6 {
            try Backup.make(i % 2 == 0 ? .automatic : .beforeImport, store: store, folder: folder, keep: 3,
                            now: base.addingTimeInterval(Double(i) * 3600), encryption: .none)
        }
        let list = Backup.list(in: folder)
        XCTAssertEqual(list.filter { $0.reason == .manual }.count, 1)
        XCTAssertEqual(list.filter { $0.reason.isPruned }.count, 3)
        XCTAssertEqual(list.first?.date, base.addingTimeInterval(6 * 3600), "newest first")
    }

    func testBackupFilenameIncludesHostNameAndParsesLegacy() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        try withStore(store) { $0.insert(Account(name: "A")) }
        let t1 = Date(timeIntervalSince1970: 1_800_000_000)
        let t2 = t1.addingTimeInterval(3600)

        let labeled = try Backup.make(.manual, store: store, folder: folder, now: t1,
                                      encryption: .none, hostName: "Brent's MacBook [Pro]/1")
        let legacy = try Backup.make(.automatic, store: store, folder: folder, now: t2,
                                     encryption: .none, hostName: nil)

        XCTAssertTrue(labeled.lastPathComponent.contains("[Brent's MacBook Pro 1]"))
        XCTAssertFalse(legacy.lastPathComponent.contains("["))

        let items = Backup.list(in: folder)
        XCTAssertEqual(items.count, 2)
        let parsedLegacy = try XCTUnwrap(items.first { $0.url.lastPathComponent == legacy.lastPathComponent })
        XCTAssertNil(parsedLegacy.hostName)
        XCTAssertEqual(parsedLegacy.reason, .automatic)
        XCTAssertEqual(parsedLegacy.date, t2)

        let parsedLabeled = try XCTUnwrap(items.first { $0.url.lastPathComponent == labeled.lastPathComponent })
        XCTAssertEqual(parsedLabeled.hostName, "Brent's MacBook Pro 1")
        XCTAssertEqual(parsedLabeled.reason, .manual)
        XCTAssertEqual(parsedLabeled.date, t1)
    }

    func testPruneIsScopedPerMac() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        try withStore(store) { $0.insert(Account(name: "A")) }
        let base = Date(timeIntervalSince1970: 1_800_000_000)

        for i in 1...3 {
            try Backup.make(.automatic, store: store, folder: folder, keep: 2,
                            now: base.addingTimeInterval(Double(i) * 60),
                            encryption: .none, hostName: "Mac Studio")
        }
        for i in 1...5 {
            try Backup.make(.automatic, store: store, folder: folder, keep: 2,
                            now: base.addingTimeInterval(Double(10 + i) * 60),
                            encryption: .none, hostName: "MacBook Pro")
        }

        let list = Backup.list(in: folder)
        let studio = list.filter { $0.hostName == "Mac Studio" }
        let laptop = list.filter { $0.hostName == "MacBook Pro" }
        XCTAssertEqual(studio.count, 2, "Mac Studio pruned to its own keep count")
        XCTAssertEqual(laptop.count, 2, "MacBook Pro pruned to its own keep count without touching Mac Studio")
    }

    func testAutomaticBackupSkippedWhenRestoreIsPending() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        try withStore(store) { $0.insert(Account(name: "A")) }
        let defaults = UserDefaults(suiteName: "MacMoneyAutoSkipTests-\(UUID().uuidString)")!
        defaults.set(true, forKey: Backup.Key.auto)

        let manual = try Backup.make(.manual, store: store, folder: folder, encryption: .none)
        // Simulate a pending restore recorded in defaults before relaunch terminate fires.
        defaults.set(manual.path, forKey: Backup.Key.pendingRestore)

        Backup.makeAutomaticIfDue(store: store, folder: folder, defaults: defaults, encryption: .none)
        let autos = Backup.list(in: folder).filter { $0.reason == .automatic }
        XCTAssertTrue(autos.isEmpty, "must not write a redundant Automatic backup while a restore is pending")
    }

    func testRestoreRejectsNonBackupFiles() throws {
        let junk = dir.appendingPathComponent("junk.macmoneybackup")
        try Data("not a database".utf8).write(to: junk)
        XCTAssertThrowsError(try Backup.scheduleRestore(from: junk))
        XCTAssertNil(UserDefaults.standard.string(forKey: Backup.Key.pendingRestore))
    }

    func testDataCheckFindsBrokenTransfer() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let config = ModelConfiguration("Test", schema: Schema(Schema1.models), url: store, cloudKitDatabase: .none)
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: config)
        let ctx = ModelContext(container)
        let a = Account(name: "Checking"), b = Account(name: "Savings")
        ctx.insert(a); ctx.insert(b)
        let e = Entry(account: a, date: Day.today, amountCents: -5000)
        e.transferAccount = b
        e.transferPeerUUID = UUID()      // peer doesn't exist
        ctx.insert(e)
        try ctx.save()
        let r = DataCheck.run(context: ctx, store: store)
        XCTAssertTrue(r.healthy)
        XCTAssertTrue(r.issues.contains { $0.title.contains("missing the other side") })
    }

    /// A backup made by an older version (before a kind of record existed) restores into this
    /// version: everything in it comes back, and the newer features start empty and work.
    func testBackupFromOlderVersionRestoresAndGainsNewFeatures() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        let old = dir.appendingPathComponent("Old.store")

        // The data file as an earlier version wrote it: no asset list yet.
        let olderModels = Schema1.models.filter { ObjectIdentifier($0) != ObjectIdentifier(Asset.self) }
        XCTAssertEqual(olderModels.count, Schema1.models.count - 1)
        do {
            let config = ModelConfiguration("Test", schema: Schema(olderModels), url: old, cloudKitDatabase: .none)
            let ctx = ModelContext(try ModelContainer(for: Schema(olderModels), configurations: config))
            let a = Account(name: "Checking")
            ctx.insert(a)
            a.openingBalanceCents = 1_234_56
            let b = Business(name: "Studio")
            ctx.insert(b)
            let e = Entry(account: a, date: Day.date(year: 2024, month: 3, day: 1), amountCents: -42_00)
            ctx.insert(e)
            e.business = b
            e.memo = "from the old version"
            try ctx.save()
        }
        let backup = try Backup.make(.manual, store: old, folder: folder, encryption: .none)

        // Today's data, made by this version, is replaced by the old backup.
        try withStore(store) { ctx in
            ctx.insert(Account(name: "Newer account"))
            ctx.insert(Asset(name: "Newer asset"))
        }
        try Backup.scheduleRestore(from: backup)
        let msg = Backup.applyPendingRestore(store: store, folder: folder, encryption: .none)
        XCTAssertTrue(msg?.hasPrefix("Restored") ?? false, msg ?? "nil")

        try withStore(store) { ctx in
            let accounts = try ctx.fetch(FetchDescriptor<Account>())
            XCTAssertEqual(accounts.map(\.name), ["Checking"])
            XCTAssertEqual(accounts.first?.openingBalanceCents, 1_234_56)
            let e = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Entry>()).first)
            XCTAssertEqual(e.memo, "from the old version")
            XCTAssertEqual(e.business?.name, "Studio")
            XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Asset>()), 0, "the old file had no assets")
            // The newer feature works on the restored file.
            let asset = Asset(name: "Camera")
            asset.businessUUID = e.business?.uuid
            asset.yearAmounts = [2025: 500_00]
            ctx.insert(asset)
        }
        try withStore(store) { ctx in
            XCTAssertEqual(try ctx.fetch(FetchDescriptor<Asset>()).first?.yearAmounts[2025], 500_00)
        }
        XCTAssertEqual(try Backup.integrityCheck(store), ["ok"])
        // And the newer data that was replaced is still there in the safety backup.
        let safety = try XCTUnwrap(Backup.list(in: folder).first { $0.reason == .beforeRestore })
        try withStore(safety.url) { ctx in XCTAssertEqual(try ctx.fetch(FetchDescriptor<Asset>()).first?.name, "Newer asset") }
    }

    /// The asset list is in the data file, so backups carry it.
    func testAssetsComeBackFromABackup() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        let businessID = UUID()
        try withStore(store) { ctx in
            let a = Asset(name: "Printer")
            a.businessUUID = businessID
            a.costCents = 1_895_00
            a.method = "5-yr MACRS"
            a.priorDepreciationCents = 100_00
            a.yearAmounts = [2024: 379_00, 2025: 606_40]
            a.placedInService = Day.date(year: 2024, month: 8, day: 22)
            ctx.insert(a)
        }
        let backup = try Backup.make(.manual, store: store, folder: folder, encryption: .password("correct horse"))
        try withStore(store) { ctx in for a in try ctx.fetch(FetchDescriptor<Asset>()) { ctx.delete(a) } }
        try Backup.scheduleRestore(from: backup, password: "correct horse", stagingFolder: dir)
        _ = Backup.applyPendingRestore(store: store, folder: folder, encryption: .none)
        try withStore(store) { ctx in
            let a = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Asset>()).first)
            XCTAssertEqual(a.name, "Printer")
            XCTAssertEqual(a.businessUUID, businessID)
            XCTAssertEqual(a.yearAmounts, [2024: 379_00, 2025: 606_40])
            XCTAssertEqual(a.remainingCents(), 809_60)
            XCTAssertEqual(a.placedInService, Day.date(year: 2024, month: 8, day: 22))
        }
    }

    /// Tags, tag links on entries & purchase items, and active/inactive business flags all survive
    /// encrypted and unencrypted backup/restore round trips.
    func testTagsAndMultiBusinessBackupAndRestoreRoundTrip() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        var saxID = UUID(), sfeID = UUID(), tagID = UUID()

        try withStore(store) { ctx in
            let sax = Business(name: "Sax"); sax.isActive = false
            let sfe = Business(name: "Sir Force Experience"); sfe.isActive = true
            ctx.insert(sax); ctx.insert(sfe)
            saxID = sax.uuid; sfeID = sfe.uuid

            let tag = Tag(name: "Live Rig", color: .purple)
            tag.notes = "Touring gear"
            ctx.insert(tag)
            tagID = tag.uuid

            let acct = Account(name: "Card", kind: .creditCard); ctx.insert(acct)
            let e = Entry(account: acct, date: Day.date(year: 2026, month: 5, day: 10), amountCents: -99_00)
            e.business = sfe
            e.tags = [tag.uuid]
            ctx.insert(e)

            let p = Purchase(vendor: "Amazon", date: Day.date(year: 2026, month: 5, day: 8))
            p.entryUUID = e.uuid
            ctx.insert(p)
            let pi = PurchaseItem(name: "In-Ear Monitors", amountCents: 99_00)
            pi.assignment = .business(sfe.uuid)
            pi.taxLine = .supplies
            pi.tags = [tag.uuid]
            ctx.insert(pi); pi.purchase = p

            let rule = PayeeRule(payeePattern: "Sweetwater")
            rule.assignment = .business(sfe.uuid)
            rule.taxLine = .supplies
            rule.tags = [tag.uuid]
            ctx.insert(rule)
        }

        let backup = try Backup.make(.manual, store: store, folder: folder, encryption: .password("tour gear"))
        try FileManager.default.removeItem(at: store)
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: store.path + suffix) }

        try Backup.scheduleRestore(from: backup, password: "tour gear", stagingFolder: dir)
        let msg = Backup.applyPendingRestore(store: store, folder: folder, encryption: .none)
        XCTAssertTrue(msg?.hasPrefix("Restored") ?? false, msg ?? "nil")

        try withStore(store) { ctx in
            let businesses = try ctx.fetch(FetchDescriptor<Business>())
            let sax = try XCTUnwrap(businesses.first { $0.uuid == saxID })
            let sfe = try XCTUnwrap(businesses.first { $0.uuid == sfeID })
            XCTAssertFalse(sax.isActive)
            XCTAssertTrue(sfe.isActive)

            let tag = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Tag>()).first)
            XCTAssertEqual(tag.uuid, tagID)
            XCTAssertEqual(tag.name, "Live Rig")
            XCTAssertEqual(tag.color, .purple)
            XCTAssertEqual(tag.notes, "Touring gear")

            let e = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Entry>()).first)
            XCTAssertEqual(e.tags, [tagID])

            let pi = try XCTUnwrap(try ctx.fetch(FetchDescriptor<PurchaseItem>()).first)
            XCTAssertEqual(pi.businessUUID, sfeID)
            XCTAssertEqual(pi.tags, [tagID])

            let rule = try XCTUnwrap(try ctx.fetch(FetchDescriptor<PayeeRule>()).first)
            XCTAssertEqual(rule.payeePattern, "Sweetwater")
            XCTAssertEqual(rule.businessUUID, sfeID)
            XCTAssertEqual(rule.tags, [tagID])

            let report = ScheduleCReport(
                business: sfe,
                range: Day.date(year: 2026, month: 1, day: 1)...Day.date(year: 2026, month: 12, day: 31),
                context: ctx
            )
            XCTAssertEqual(report.cents(.supplies), 99_00)
        }
    }

    /// A backup created by an older version (no `Tag` table, no `isArchived` on `Business`,
    /// no `tagUUIDs` on `Entry` or `PurchaseItem`) restores cleanly into this version:
    /// existing businesses remain active, entries/items start with no tags, and new tags work.
    func testOldBackupWithoutTagsOrArchivedColumnRestoresCleanly() throws {
        let store = dir.appendingPathComponent("MacMoney.store")
        let folder = dir.appendingPathComponent("Backups")
        let legacy = dir.appendingPathComponent("Legacy.store")

        // Create a real SwiftData SQLite store with the pre-update schema (no Tag, no Business.isArchived,
        // no Entry.tagUUIDs, no PurchaseItem.tagUUIDs) so Core Data writes a genuine older Z_MODELCACHE.
        let legacySchema = Schema([
            LegacyV0.Account.self,
            LegacyV0.Business.self,
            LegacyV0.Entry.self,
            LegacyV0.Purchase.self,
            LegacyV0.PurchaseItem.self,
        ])
        let bizUUID = UUID()
        do {
            let config = ModelConfiguration("Legacy", schema: legacySchema, url: legacy, cloudKitDatabase: .none)
            let container = try ModelContainer(for: legacySchema, configurations: config)
            let ctx = ModelContext(container)
            let b = LegacyV0.Business(uuid: bizUUID, name: "Sax"); ctx.insert(b)
            let a = LegacyV0.Account(name: "Checking"); a.business = b; ctx.insert(a)
            let e = LegacyV0.Entry(account: a, date: Day.date(year: 2025, month: 8, day: 1), amountCents: -75_00); ctx.insert(e)
            let p = LegacyV0.Purchase(vendor: "Amazon", date: Day.date(year: 2025, month: 8, day: 1)); ctx.insert(p)
            let pi = LegacyV0.PurchaseItem(name: "Case", amountCents: 75_00, businessUUID: bizUUID, taxLineRaw: TaxLine.supplies.rawValue)
            ctx.insert(pi); pi.purchase = p
            try ctx.save()
        }

        let legacyBackup = try Backup.make(.manual, store: legacy, folder: folder, encryption: .none)

        // Confirm the legacy backup SQLite file truly lacks ZTAG, ZPAYEERULE, ZISARCHIVED, and ZTAGUUIDS.
        XCTAssertEqual(try Backup.scalar(legacyBackup, "SELECT count(*) FROM sqlite_master WHERE name = 'ZTAG'"), 0)
        XCTAssertEqual(try Backup.scalar(legacyBackup, "SELECT count(*) FROM sqlite_master WHERE name = 'ZPAYEERULE'"), 0)
        XCTAssertEqual(try Backup.scalar(legacyBackup, "SELECT count(*) FROM sqlite_master WHERE name = 'ZBUSINESS' AND sql LIKE '%ZISARCHIVED%'"), 0)
        XCTAssertEqual(try Backup.scalar(legacyBackup, "SELECT count(*) FROM sqlite_master WHERE name = 'ZENTRY' AND sql LIKE '%ZTAGUUIDS%'"), 0)
        XCTAssertEqual(try Backup.scalar(legacyBackup, "SELECT count(*) FROM sqlite_master WHERE name = 'ZPURCHASEITEM' AND sql LIKE '%ZTAGUUIDS%'"), 0)

        try Backup.scheduleRestore(from: legacyBackup)
        let msg = Backup.applyPendingRestore(store: store, folder: folder, encryption: .none)
        XCTAssertTrue(msg?.hasPrefix("Restored") ?? false, msg ?? "nil")

        // Open the restored legacy backup with the current schema (including Tag, isArchived, tagUUIDs).
        try withStore(store) { ctx in
            let b = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Business>()).first)
            XCTAssertEqual(b.uuid, bizUUID)
            XCTAssertEqual(b.name, "Sax")
            XCTAssertTrue(b.isActive, "legacy businesses must migrate as active")

            let e = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Entry>()).first)
            XCTAssertEqual(e.amountCents, -75_00)
            XCTAssertTrue(e.tags.isEmpty)

            let pi = try XCTUnwrap(try ctx.fetch(FetchDescriptor<PurchaseItem>()).first)
            XCTAssertEqual(pi.name, "Case")
            XCTAssertEqual(pi.businessUUID, bizUUID)
            XCTAssertTrue(pi.tags.isEmpty)

            // New tag and payee-rule features work immediately on the restored legacy store.
            let tag = try XCTUnwrap(TagStore.findOrCreate(named: "Migrated", color: .green, in: ctx))
            pi.tags = [tag.uuid]
            e.tags = [tag.uuid]
            let rule = PayeeRule(payeePattern: "Legacy Vendor")
            rule.assignment = .business(b.uuid)
            ctx.insert(rule)
        }
        try withStore(store) { ctx in
            let tags = try ctx.fetch(FetchDescriptor<Tag>())
            XCTAssertEqual(tags.map(\.name), ["Migrated"])
            let rules = try ctx.fetch(FetchDescriptor<PayeeRule>())
            XCTAssertEqual(rules.map(\.payeePattern), ["Legacy Vendor"])
            let pi = try XCTUnwrap(try ctx.fetch(FetchDescriptor<PurchaseItem>()).first)
            XCTAssertEqual(pi.tags, Set(tags.map(\.uuid)))
            let e = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Entry>()).first)
            XCTAssertEqual(e.tags, Set(tags.map(\.uuid)))
        }
        XCTAssertEqual(try Backup.integrityCheck(store), ["ok"])
    }
}

/// Minimal pre-tag, pre-`isArchived` model shapes used strictly to generate a realistic legacy backup file.
private enum LegacyV0 {
    @Model final class Business {
        var uuid: UUID = UUID()
        var name: String = ""
        var ein: String?
        var notes: String?
        @Relationship(deleteRule: .nullify, inverse: \LegacyV0.Account.business) var accounts: [LegacyV0.Account]? = []
        @Relationship(deleteRule: .nullify, inverse: \LegacyV0.Entry.business) var entries: [LegacyV0.Entry]? = []
        init(uuid: UUID = UUID(), name: String) { self.uuid = uuid; self.name = name }
    }

    @Model final class Account {
        var uuid: UUID = UUID()
        var name: String = ""
        var kindRaw: String = AccountKind.bank.rawValue
        var isClosed: Bool = false
        var openingBalanceCents: Int = 0
        var importHints: String = ""
        var isBusiness: Bool = false
        var business: LegacyV0.Business?
        @Relationship(deleteRule: .cascade, inverse: \LegacyV0.Entry.account) var entries: [LegacyV0.Entry]? = []
        init(name: String) { self.name = name }
    }

    @Model final class Entry {
        var uuid: UUID = UUID()
        var account: LegacyV0.Account?
        var date: Date = Date()
        var amountCents: Int = 0
        var statusRaw: String = ClearedStatus.uncleared.rawValue
        var isVoid: Bool = false
        var isFlagged: Bool = false
        var splitOrder: Int = 0
        var business: LegacyV0.Business?
        var isPersonal: Bool = false
        var businessPercent: Int = 100
        init(account: LegacyV0.Account?, date: Date, amountCents: Int) {
            self.account = account; self.date = date; self.amountCents = amountCents
        }
    }

    @Model final class Purchase {
        var uuid: UUID = UUID()
        var vendor: String = ""
        var orderNumber: String = ""
        var date: Date = Date()
        var source: String = "manual"
        var cardLast4: String = ""
        var usedGiftCard: Bool = false
        var refundCents: Int = 0
        var notes: String = ""
        var link: String = ""
        var created: Date = Date()
        @Relationship(deleteRule: .cascade, inverse: \LegacyV0.PurchaseItem.purchase) var items: [LegacyV0.PurchaseItem]? = []
        init(vendor: String, date: Date) { self.vendor = vendor; self.date = date }
    }

    @Model final class PurchaseItem {
        var uuid: UUID = UUID()
        var purchase: LegacyV0.Purchase?
        var name: String = ""
        var asin: String = ""
        var department: String = ""
        var quantity: Int = 1
        var amountCents: Int = 0
        var businessUUID: UUID?
        var isPersonal: Bool = false
        var taxLineRaw: String?
        var businessPercent: Int = 100
        var purpose: String = ""
        var returned: Bool = false
        var isHidden: Bool = false
        var notes: String = ""
        var created: Date = Date()
        init(name: String, amountCents: Int, businessUUID: UUID?, taxLineRaw: String?) {
            self.name = name; self.amountCents = amountCents; self.businessUUID = businessUUID; self.taxLineRaw = taxLineRaw
        }
    }
}
