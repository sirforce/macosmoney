import XCTest
import SwiftUI
import AppKit
import SwiftData
@testable import MacMoney

@MainActor
final class EntryUndoTests: XCTestCase {
    private var context: ModelContext!
    private var undo: UndoManager!
    private var checking: Account!
    private var savings: Account!

    override func setUp() async throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        context = ModelContext(container)
        undo = UndoManager()
        undo.groupsByEvent = false
        checking = Account(name: "Checking")
        savings = Account(name: "Savings")
        context.insert(checking)
        context.insert(savings)
        try context.save()
    }

    private func entries() throws -> [Entry] {
        try context.fetch(FetchDescriptor<Entry>()).filter { !$0.isDeleted }
    }

    /// Saves a draft the way the transaction form does, as one undo step.
    @discardableResult
    private func save(_ draft: EntryDraft, editing: Entry? = nil) throws -> Entry {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        return try EntryUndo.record(editing == nil ? "New Transaction" : "Edit Transaction", context: context, undoManager: undo,
                                    touching: editing.map { [$0] } ?? [],
                                    change: { try EntryStore(context: context).save(draft, into: checking, editing: editing) },
                                    result: { [$0] })
    }

    private func draft(_ payee: String, _ amount: String) -> EntryDraft {
        var d = EntryDraft()
        d.payeeName = payee
        d.amount = amount
        d.date = Day.date(year: 2026, month: 11, day: 1)
        return d
    }

    func testUndoAndRedoAnAmountChange() throws {
        let e = try save(draft("Grocer", "42.10"))
        var d = EntryDraft(e)
        d.amount = "24.10"
        try save(d, editing: e)
        XCTAssertEqual(e.amountCents, -2410)
        XCTAssertEqual(undo.undoActionName, "Edit Transaction")

        undo.undo()
        XCTAssertEqual(e.amountCents, -4210)
        undo.redo()
        XCTAssertEqual(e.amountCents, -2410)
    }

    func testSavingWithNoChangeAddsNoUndoStep() throws {
        let e = try save(draft("Grocer", "42.10"))
        // No undo group is open, so registering anything here would raise.
        try EntryUndo.record("Edit Transaction", context: context, undoManager: undo, touching: [e],
                             change: { try EntryStore(context: context).save(EntryDraft(e), into: checking, editing: e) },
                             result: { [$0] })
        XCTAssertEqual(undo.undoActionName, "New Transaction")
        undo.undo()
        XCTAssertTrue(try entries().isEmpty)
    }

    func testUndoNewTransferRemovesBothSidesAndRedoRestoresThem() throws {
        var d = draft("", "100")
        d.kind = .transfer
        d.transferAccountID = savings.persistentModelID
        let e = try save(d)
        let uuids = Set(try entries().map(\.uuid))
        XCTAssertEqual(uuids.count, 2)

        undo.undo()
        XCTAssertTrue(try entries().isEmpty)
        undo.redo()
        let back = try entries()
        XCTAssertEqual(Set(back.map(\.uuid)), uuids)
        let restored = try XCTUnwrap(back.first { $0.uuid == e.uuid })
        XCTAssertEqual(restored.transferAccount, savings)
        XCTAssertEqual(EntryStore(context: context).peerEntry(of: restored)?.account, savings)
    }

    func testUndoDeleteRestoresSplitsAndPeer() throws {
        let e = try save(draft("Store", "30"))
        let food = Category(name: "Food")
        context.insert(food)
        for (i, cents) in [-1000, -2000].enumerated() {
            let line = Entry(account: checking, date: e.date, amountCents: cents)
            line.splitOrder = i
            line.category = food
            context.insert(line)
            line.splitParent = e
        }
        e.status = .cleared
        try context.save()

        undo.beginUndoGrouping()
        EntryUndo.record("Delete Transaction", context: context, undoManager: undo, touching: [e],
                         change: { EntryStore(context: context).delete(e) }, result: { [] })
        undo.endUndoGrouping()
        XCTAssertTrue(try entries().isEmpty)

        undo.undo()
        let parent = try XCTUnwrap(try entries().first { $0.splitParent == nil })
        XCTAssertEqual(parent.uuid, e.uuid)
        XCTAssertEqual(parent.status, .cleared)
        XCTAssertEqual(parent.payee?.name, "Store")
        XCTAssertEqual(parent.sortedSplits.map(\.amountCents), [-1000, -2000])
        XCTAssertEqual(parent.sortedSplits.first?.category, food)
    }

    func testRegisterChangeUndo() throws {
        let e = try save(draft("Grocer", "5"))
        undo.beginUndoGrouping()
        EntryUndo.change("Mark Cleared", e, context: context, undoManager: undo) { $0.status = .cleared }
        undo.endUndoGrouping()
        XCTAssertEqual(e.status, .cleared)
        undo.undo()
        XCTAssertEqual(e.status, .uncleared)
    }
}

@MainActor
final class DayFocusDatePickerTests: XCTestCase {
    private var window: NSWindow!

    override func setUp() async throws {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
    }

    override func tearDown() async throws {
        window.close()
        window = nil
    }

    private func makePicker(locale identifier: String = "en_US",
                            year: Int = 2026, month: Int = 6, day: Int = 10,
                            attach: Bool = true) -> DayFocusNSDatePicker {
        let picker = DayFocusNSDatePicker(frame: NSRect(x: 20, y: 20, width: 150, height: 28))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        picker.calendar = cal
        picker.timeZone = .current
        picker.locale = Locale(identifier: identifier)
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = .yearMonthDay
        picker.isContinuous = true
        picker.dateValue = Day.toLocal(Day.date(year: year, month: month, day: day))
        if attach { window.contentView?.addSubview(picker) }
        return picker
    }

    private func sendKey(_ picker: NSDatePicker, keyCode: UInt16, chars: String) {
        guard let ev = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: chars,
            charactersIgnoringModifiers: chars,
            isARepeat: false,
            keyCode: keyCode
        ) else {
            XCTFail("Could not synthesize key event")
            return
        }
        picker.keyDown(with: ev)
    }

    private func components(of picker: NSDatePicker) -> (year: Int, month: Int, day: Int) {
        let normalized = Day.normalize(picker.dateValue)
        let c = Day.calendar.dateComponents([.year, .month, .day], from: normalized)
        return (c.year!, c.month!, c.day!)
    }

    func testFocusDaySelectsDaySubfieldAcrossLocales() {
        let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        for localeID in ["en_US", "en_GB", "ja_JP", "sv_SE", "de_DE"] {
            let picker = makePicker(locale: localeID, year: 2026, month: 6, day: 10)
            picker.focusDay()
            XCTAssertTrue(window.firstResponder === picker, "Picker should be first responder for \(localeID)")
            sendKey(picker, keyCode: 126, chars: up)
            let c = components(of: picker)
            XCTAssertEqual(c.year, 2026, "Year should not change for \(localeID)")
            XCTAssertEqual(c.month, 6, "Month should not change for \(localeID)")
            XCTAssertEqual(c.day, 11, "Day should increment from 10 to 11 for \(localeID)")
            picker.removeFromSuperview()
        }
    }

    func testFocusDayResetsFromPreviouslySelectedYearOrMonth() {
        let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        for priorRightSteps in 0...2 {
            let picker = makePicker(locale: "en_US", year: 2026, month: 6, day: 10)
            window.makeFirstResponder(picker)
            for _ in 0..<priorRightSteps { sendKey(picker, keyCode: 124, chars: right) }
            // Simulate clicking back into the register before double-clicking Date again.
            window.makeFirstResponder(nil)

            picker.focusDay()
            sendKey(picker, keyCode: 126, chars: up)
            let c = components(of: picker)
            XCTAssertEqual(c.year, 2026)
            XCTAssertEqual(c.month, 6)
            XCTAssertEqual(c.day, 11, "Should focus day even when subfield \(priorRightSteps) was last active")
            picker.removeFromSuperview()
        }
    }

    func testTypingTwoDigitsAfterFocusDayChangesOnlyDay() {
        let picker = makePicker(locale: "en_US", year: 2026, month: 6, day: 10)
        picker.focusDay()
        sendKey(picker, keyCode: 19, chars: "2")
        sendKey(picker, keyCode: 23, chars: "5")
        let c = components(of: picker)
        XCTAssertEqual(c.year, 2026)
        XCTAssertEqual(c.month, 6)
        XCTAssertEqual(c.day, 25)
    }

    func testCommitPendingEditFlushesBufferedSingleDigit() {
        final class ActionSpy: NSObject {
            var latestDay: Date?
            @objc func changed(_ sender: NSDatePicker) { latestDay = Day.normalize(sender.dateValue) }
        }
        let spy = ActionSpy()
        let picker = makePicker(locale: "en_US", year: 2026, month: 6, day: 10)
        picker.target = spy
        picker.action = #selector(ActionSpy.changed(_:))

        picker.focusDay()
        sendKey(picker, keyCode: 19, chars: "2")
        picker.commitPendingEdit()

        XCTAssertEqual(spy.latestDay, Day.date(year: 2026, month: 6, day: 2))
        XCTAssertEqual(components(of: picker).day, 2)
    }

    func testDiscardPendingEditRestoresOriginalDateWithoutFiringAction() {
        final class ActionSpy: NSObject {
            var callCount = 0
            @objc func changed(_ sender: NSDatePicker) { callCount += 1 }
        }
        let spy = ActionSpy()
        let original = Day.date(year: 2026, month: 6, day: 10)
        let picker = makePicker(locale: "en_US", year: 2026, month: 6, day: 10)
        picker.target = spy
        picker.action = #selector(ActionSpy.changed(_:))

        picker.focusDay()
        sendKey(picker, keyCode: 19, chars: "2")
        picker.discardPendingEdit(restoring: Day.toLocal(original))

        XCTAssertEqual(spy.callCount, 0)
        XCTAssertEqual(Day.normalize(picker.dateValue), original)
    }

    func testDisabledPickerIgnoresFocusDay() {
        let picker = makePicker(locale: "en_US")
        picker.isEnabled = false
        picker.focusDay()
        XCTAssertFalse(window.firstResponder === picker)
    }

    func testFocusDayBeforeAttachDefersUntilWindowAttach() {
        let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        let picker = makePicker(locale: "en_US", year: 2026, month: 6, day: 10, attach: false)
        picker.focusDay()
        window.contentView?.addSubview(picker)

        let exp = expectation(description: "deferred focusDay runs")
        DispatchQueue.main.async { exp.fulfill() }
        wait(for: [exp], timeout: 1.0)

        XCTAssertTrue(window.firstResponder === picker)
        sendKey(picker, keyCode: 126, chars: up)
        XCTAssertEqual(components(of: picker).day, 11)
    }

    private final class FocusTriggerBox: ObservableObject {
        @Published var field: EntryFormView.Field?
    }

    private struct FormTestHost: View {
        let account: Account
        let entry: Entry
        @ObservedObject var trigger: FocusTriggerBox
        let onSaved: (Entry?) -> Void

        var body: some View {
            EntryFormView(
                account: account,
                entry: entry,
                focusRequest: $trigger.field,
                onSaved: onSaved
            )
            .frame(width: 780)
        }
    }

    func testEntryFormViewFocusRequestDateEditsOnlyDayAndSavesOnReturn() throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let checking = Account(name: "Checking")
        ctx.insert(checking)
        let entry = Entry(account: checking, date: Day.date(year: 2026, month: 6, day: 10), amountCents: -4200)
        ctx.insert(entry)
        try ctx.save()

        let ledgerIndex = LedgerIndex()
        ledgerIndex.start(ctx)
        let trigger = FocusTriggerBox()
        var savedCount = 0

        let root = FormTestHost(account: checking, entry: entry, trigger: trigger) { _ in
            savedCount += 1
        }
        .modelContainer(container)
        .environment(ledgerIndex)

        let hostWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 320),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
        hostWindow.isReleasedWhenClosed = false
        hostWindow.contentViewController = NSHostingController(rootView: root)
        hostWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        defer { hostWindow.orderOut(nil) }

        func pump(_ seconds: TimeInterval = 0.2) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }
        func send(_ keyCode: UInt16, _ chars: String) {
            let ev = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: hostWindow.windowNumber, context: nil,
                characters: chars, charactersIgnoringModifiers: chars,
                isARepeat: false, keyCode: keyCode
            )!
            hostWindow.sendEvent(ev)
        }

        pump(0.25)

        // Simulate double-clicking the Date cell in RegisterView.
        trigger.field = .date
        pump(0.25)

        XCTAssertNil(trigger.field, "EntryFormView should consume the focus request")
        XCTAssertTrue(hostWindow.firstResponder is DayFocusNSDatePicker,
                      "Date picker should be first responder, got \(String(describing: hostWindow.firstResponder))")

        // Press Up arrow then Return: should increment only the day (10 -> 11) and save.
        send(126, String(UnicodeScalar(NSUpArrowFunctionKey)!))
        send(36, "\r")
        pump(0.2)

        XCTAssertEqual(savedCount, 1)
        XCTAssertEqual(entry.date, Day.date(year: 2026, month: 6, day: 11))

        // Focus Date again, type single digit "5" and press Return immediately: should save day 5.
        hostWindow.makeFirstResponder(nil)
        trigger.field = .date
        pump(0.25)
        XCTAssertTrue(hostWindow.firstResponder is DayFocusNSDatePicker)

        send(23, "5")
        send(36, "\r")
        pump(0.2)

        XCTAssertEqual(savedCount, 2)
        XCTAssertEqual(entry.date, Day.date(year: 2026, month: 6, day: 5))
    }
}
