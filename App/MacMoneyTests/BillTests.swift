import XCTest
import SwiftUI
import AppKit
import SwiftData
@testable import MacMoney

@MainActor
final class BillTests: XCTestCase {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return ModelContext(container)
    }

    func testMonthlyKeepsAnchorDay() {
        let jan31 = Day.date(year: 2027, month: 1, day: 31)
        let feb = Recurrence.next(after: jan31, unit: .month, every: 1, anchorDay: 31)!
        XCTAssertEqual(feb, Day.date(year: 2027, month: 2, day: 28))
        let mar = Recurrence.next(after: feb, unit: .month, every: 1, anchorDay: 31)!
        XCTAssertEqual(mar, Day.date(year: 2027, month: 3, day: 31))
        XCTAssertEqual(Recurrence.next(after: jan31, unit: .month, every: 3, anchorDay: 31), Day.date(year: 2027, month: 4, day: 30))
        XCTAssertEqual(Recurrence.next(after: jan31, unit: .week, every: 4, anchorDay: 0), Day.date(year: 2027, month: 2, day: 28))
    }

    func testOccurrencesRespectEnd() {
        let bill = Bill(amountCents: -5000, nextDue: Day.date(year: 2027, month: 1, day: 15))
        bill.anchorDay = 15
        bill.remainingOccurrences = 3
        XCTAssertEqual(bill.occurrences(through: Day.date(year: 2028, month: 1, day: 1)).count, 3)
        bill.remainingOccurrences = nil
        bill.endDate = Day.date(year: 2027, month: 4, day: 1)
        XCTAssertEqual(bill.occurrences(through: Day.date(year: 2028, month: 1, day: 1)).count, 3)
    }

    func testEnterBillPostsEntryAndAdvances() throws {
        let ctx = try makeContext()
        let checking = Account(name: "Checking")
        ctx.insert(checking)
        let bill = Bill(amountCents: -12345, nextDue: Day.date(year: 2027, month: 1, day: 26))
        bill.anchorDay = 26
        bill.account = checking
        bill.payee = Payee(name: "Mortgage Co")
        ctx.insert(bill)

        let store = BillStore(context: ctx)
        let e = try store.enter(bill, as: store.draft(for: bill))
        XCTAssertEqual(e.amountCents, -12345)
        XCTAssertEqual(e.date, Day.date(year: 2027, month: 1, day: 26))
        XCTAssertEqual(e.account, checking)
        XCTAssertEqual(e.billUUID, bill.uuid)
        XCTAssertEqual(bill.nextDue, Day.date(year: 2027, month: 2, day: 26))
    }

    func testFlagClearsOnReconcileAndBillsCanFlag() throws {
        let ctx = try makeContext()
        let checking = Account(name: "Checking")
        ctx.insert(checking)
        let bill = Bill(amountCents: -5000, nextDue: Day.date(year: 2027, month: 1, day: 5))
        bill.account = checking
        bill.flagOnEnter = true
        ctx.insert(bill)
        let store = BillStore(context: ctx)
        let e = try store.enter(bill, as: store.draft(for: bill))
        XCTAssertTrue(e.isFlagged, "Auto-pay bills enter flagged")
        e.status = .cleared
        XCTAssertTrue(e.isFlagged)
        e.status = .reconciled
        XCTAssertFalse(e.isFlagged, "Reconciling clears the flag")
    }

    func testForecastDoesNotDoubleCountEnteredBills() throws {
        let ctx = try makeContext()
        let today = Day.date(year: 2027, month: 1, day: 1)
        let checking = Account(name: "Checking")
        checking.openingBalanceCents = 100_000
        ctx.insert(checking)
        let bill = Bill(amountCents: -10_000, nextDue: Day.date(year: 2027, month: 1, day: 10))
        bill.anchorDay = 10
        bill.account = checking
        ctx.insert(bill)

        // Enter January ahead of time; the bill moves to February.
        let store = BillStore(context: ctx)
        try store.enter(bill, as: store.draft(for: bill))

        let f = Forecast(accounts: [checking], bills: [bill], today: today, horizon: Day.date(year: 2027, month: 3, day: 31))
        XCTAssertEqual(f.startBalanceCents, 100_000)
        XCTAssertEqual(f.events.count, 3, "Jan (entered) + Feb + Mar (projected)")
        XCTAssertEqual(f.events.filter { $0.source == .register }.count, 1)
        XCTAssertEqual(f.endBalanceCents, 70_000)
    }

    func testTransferBillAffectsBothAccounts() throws {
        let ctx = try makeContext()
        let today = Day.date(year: 2027, month: 1, day: 1)
        let checking = Account(name: "Checking"); checking.openingBalanceCents = 50_000
        let card = Account(name: "Card", kind: .creditCard)
        ctx.insert(checking); ctx.insert(card)
        let bill = Bill(amountCents: -20_000, nextDue: Day.date(year: 2027, month: 1, day: 10))
        bill.account = checking
        bill.transferAccount = card
        ctx.insert(bill)
        let horizon = Day.date(year: 2027, month: 1, day: 31)
        XCTAssertEqual(Forecast(accounts: [checking], bills: [bill], today: today, horizon: horizon).endBalanceCents, 30_000)
        XCTAssertEqual(Forecast(accounts: [card], bills: [bill], today: today, horizon: horizon).endBalanceCents, 20_000)
        XCTAssertEqual(Forecast(accounts: [checking, card], bills: [bill], today: today, horizon: horizon).endBalanceCents, 50_000)
    }

    func testNextSelectionAfterEnteringTopBillSelectsNewTopBill() throws {
        let ctx = try makeContext()
        let checking = Account(name: "Checking")
        ctx.insert(checking)

        let first = Bill(amountCents: -10_000, nextDue: Day.date(year: 2027, month: 1, day: 1))
        first.anchorDay = 1; first.account = checking; first.payee = Payee(name: "Rent")
        let second = Bill(amountCents: -5_000, nextDue: Day.date(year: 2027, month: 1, day: 5))
        second.anchorDay = 5; second.account = checking; second.payee = Payee(name: "Electric")
        let third = Bill(amountCents: -3_000, nextDue: Day.date(year: 2027, month: 1, day: 10))
        third.anchorDay = 10; third.account = checking; third.payee = Payee(name: "Internet")
        ctx.insert(first); ctx.insert(second); ctx.insert(third)
        try ctx.save()

        let bills = [first, second, third]
        let sort = [KeyPathComparator(\BillRow.nextDue)]
        let before = bills.filter(\.isActive).map(BillRow.init).sorted(using: sort)
        let enteredIndex = try XCTUnwrap(before.firstIndex { $0.id == first.persistentModelID })
        XCTAssertEqual(enteredIndex, 0)

        let store = BillStore(context: ctx)
        try store.enter(first, as: store.draft(for: first))

        let after = bills.filter(\.isActive).map(BillRow.init).sorted(using: sort)
        let nextID = BillsView.nextSelection(afterEnteringAt: enteredIndex, in: after)
        XCTAssertEqual(nextID, second.persistentModelID, "Entering top bill selects the new top bill")

        // Enter a middle bill (skipping over index 0): selection moves to the bill that slid into slot 1.
        let afterSecondRows = bills.filter(\.isActive).map(BillRow.init).sorted(using: sort)
        let thirdIndex = try XCTUnwrap(afterSecondRows.firstIndex { $0.id == third.persistentModelID })
        XCTAssertEqual(thirdIndex, 1)
        try store.enter(third, as: store.draft(for: third))
        let afterThird = bills.filter(\.isActive).map(BillRow.init).sorted(using: sort)
        XCTAssertEqual(BillsView.nextSelection(afterEnteringAt: thirdIndex, in: afterThird), first.persistentModelID)
    }

    func testNextSelectionHandlesFinishedAndEmptyBills() throws {
        let ctx = try makeContext()
        let checking = Account(name: "Checking")
        ctx.insert(checking)

        let oneTime = Bill(amountCents: -2_500, nextDue: Day.date(year: 2027, month: 1, day: 2))
        oneTime.unitRaw = RecurrenceUnit.once.rawValue
        oneTime.account = checking; oneTime.payee = Payee(name: "One-off")
        let recurring = Bill(amountCents: -4_000, nextDue: Day.date(year: 2027, month: 1, day: 8))
        recurring.anchorDay = 8; recurring.account = checking; recurring.payee = Payee(name: "Water")
        ctx.insert(oneTime); ctx.insert(recurring)
        try ctx.save()

        let store = BillStore(context: ctx)
        try store.enter(oneTime, as: store.draft(for: oneTime))
        XCTAssertFalse(oneTime.isActive)

        let sort = [KeyPathComparator(\BillRow.nextDue)]
        // With showFinished = true, oneTime stays at index 0 as inactive; nextSelection skips it for the active bill.
        let allRows = [oneTime, recurring].map(BillRow.init).sorted(using: sort)
        XCTAssertEqual(BillsView.nextSelection(afterEnteringAt: 0, in: allRows), recurring.persistentModelID)

        // With showFinished = false and no active bills left, nextSelection returns nil.
        XCTAssertNil(BillsView.nextSelection(afterEnteringAt: 0, in: []))
    }

    private func pumpRunLoop(_ seconds: TimeInterval = 0.15) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func keyDownEvent(in window: NSWindow, characters: String, keyCode: UInt16) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private struct SheetTestHost: View {
        let bill: Bill
        @Binding var isPresented: Bool
        let onEntered: () -> Void

        var body: some View {
            Color.clear
                .frame(width: 600, height: 480)
                .sheet(isPresented: $isPresented) {
                    EnterBillSheet(bill: bill, onEntered: onEntered)
                }
        }
    }

    func testEnterBillSheetPressingReturnEntersOnceAndDoesNotFocusDatePicker() throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let checking = Account(name: "Checking")
        ctx.insert(checking)
        let bill = Bill(amountCents: -7500, nextDue: Day.date(year: 2027, month: 3, day: 15))
        bill.anchorDay = 15
        bill.account = checking
        bill.payee = Payee(name: "Power Co")
        ctx.insert(bill)
        try ctx.save()

        var presented = true
        var enteredCount = 0
        let root = SheetTestHost(
            bill: bill,
            isPresented: Binding(get: { presented }, set: { presented = $0 }),
            onEntered: { enteredCount += 1 }
        ).modelContainer(container)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 480),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: root)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        pumpRunLoop(0.35)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.orderOut(nil)
        }

        let sheet = try XCTUnwrap(window.attachedSheet, "EnterBillSheet should present as a sheet")
        XCTAssertFalse(sheet.firstResponder is NSDatePicker, "DatePicker should not have initial focus")
        XCTAssertTrue(sheet.firstResponder is NSTextView, "Amount field editor should have initial focus")

        sheet.sendEvent(keyDownEvent(in: sheet, characters: "\r", keyCode: 36))
        pumpRunLoop(0.35)

        XCTAssertTrue((sheet.childWindows ?? []).isEmpty, "Pressing Return must not open a calendar popover")
        XCTAssertEqual(enteredCount, 1, "Pressing Return should enter the bill exactly once")
        XCTAssertEqual(bill.nextDue, Day.date(year: 2027, month: 4, day: 15))
        XCTAssertEqual((checking.entries ?? []).count, 1)
        XCTAssertFalse(presented, "Sheet should dismiss after entering")
    }

    func testEnterBillSheetPressingKeypadEnterEntersOnce() throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let checking = Account(name: "Checking")
        ctx.insert(checking)
        let bill = Bill(amountCents: -7500, nextDue: Day.date(year: 2027, month: 3, day: 15))
        bill.anchorDay = 15
        bill.account = checking
        bill.payee = Payee(name: "Power Co")
        ctx.insert(bill)
        try ctx.save()

        var presented = true
        var enteredCount = 0
        let root = SheetTestHost(
            bill: bill,
            isPresented: Binding(get: { presented }, set: { presented = $0 }),
            onEntered: { enteredCount += 1 }
        ).modelContainer(container)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 480),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: root)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        pumpRunLoop(0.35)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.orderOut(nil)
        }

        let sheet = try XCTUnwrap(window.attachedSheet, "EnterBillSheet should present as a sheet")
        sheet.sendEvent(keyDownEvent(in: sheet, characters: "\u{3}", keyCode: 76))
        pumpRunLoop(0.35)

        XCTAssertEqual(enteredCount, 1, "Pressing keypad Enter should enter the bill exactly once")
        XCTAssertEqual(bill.nextDue, Day.date(year: 2027, month: 4, day: 15))
        XCTAssertEqual((checking.entries ?? []).count, 1)
        XCTAssertFalse(presented, "Sheet should dismiss after entering")
    }

    func testEnterBillSheetPressingEscapeCancelsWithoutEntering() throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let checking = Account(name: "Checking")
        ctx.insert(checking)
        let bill = Bill(amountCents: -7500, nextDue: Day.date(year: 2027, month: 3, day: 15))
        bill.anchorDay = 15
        bill.account = checking
        bill.payee = Payee(name: "Power Co")
        ctx.insert(bill)
        try ctx.save()

        var presented = true
        var enteredCount = 0
        let root = SheetTestHost(
            bill: bill,
            isPresented: Binding(get: { presented }, set: { presented = $0 }),
            onEntered: { enteredCount += 1 }
        ).modelContainer(container)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 480),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: root)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        pumpRunLoop(0.35)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.orderOut(nil)
        }

        let sheet = try XCTUnwrap(window.attachedSheet, "EnterBillSheet should present as a sheet")
        sheet.sendEvent(keyDownEvent(in: sheet, characters: "\u{1b}", keyCode: 53))
        pumpRunLoop(0.35)

        XCTAssertEqual(enteredCount, 0, "Pressing Escape must not enter the bill")
        XCTAssertEqual(bill.nextDue, Day.date(year: 2027, month: 3, day: 15))
        XCTAssertEqual((checking.entries ?? []).count, 0)
        XCTAssertFalse(presented, "Pressing Escape should cancel and dismiss the sheet")
    }
}
