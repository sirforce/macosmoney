import Foundation
import SwiftData

/// Business, Schedule C line and category changes for a mixed selection of register transactions and
/// purchase items (the Tags page), with one undo step for the whole selection.
@MainActor
struct TaggedBulkEdit {
    let context: ModelContext
    let undoManager: UndoManager?
    /// Editable transactions only: ones in read-only (closed) accounts are dropped.
    let entries: [Entry]
    let items: [PurchaseItem]

    init(entries: [Entry], items: [PurchaseItem], context: ModelContext, undoManager: UndoManager?) {
        self.context = context
        self.undoManager = undoManager
        self.entries = entries.filter { $0.account?.isReadOnly != true }
        self.items = items
    }

    var count: Int { entries.count + items.count }

    /// Transactions that can take a category. Splits and transfers have none of their own, and
    /// purchase items don't have the field.
    var categorizable: [Entry] { entries.filter { !$0.isSplit && !$0.isTransfer } }

    func setBusiness(_ business: Business) {
        apply("Set Business", entry: { $0.business = business; $0.isPersonal = false }, item: {
            $0.assignment = .business(business.uuid)
            if $0.taxLine == nil { $0.taxLine = PurchaseRules.suggestedLine(for: $0) }
        })
    }

    func setPersonal() {
        apply("Set Personal", entry: { $0.business = nil; $0.isPersonal = true }, item: { $0.assignment = .personal })
    }

    /// Back to the account's business for transactions, and to not reviewed for purchase items.
    func clearBusiness() {
        apply("Clear Business", entry: { $0.business = nil; $0.isPersonal = false }, item: { $0.assignment = .untagged })
    }

    /// nil means the category's own line for transactions, and no line for purchase items.
    func setTaxLine(_ line: TaxLine?) {
        apply(line == nil ? "Clear Schedule C Line" : "Set Schedule C Line",
              entry: { $0.taxLine = line }, item: { $0.taxLine = line })
    }

    func setCategory(_ category: Category?) {
        let targets = categorizable
        guard !targets.isEmpty else { return }
        EntryUndo.record("Set Category", context: context, undoManager: undoManager, touching: targets, change: {
            targets.forEach { $0.category = category }
            try? context.save()
        }, result: { targets })
    }

    // MARK: Applying with undo

    private struct ItemState: Equatable {
        var assignment: PurchaseItem.Assignment
        var taxLineRaw: String?
    }

    /// Both undo registrations happen in the same event, so ⌘Z puts back transactions and items together.
    private func apply(_ name: String, entry: (Entry) -> Void, item: (PurchaseItem) -> Void) {
        let before = Self.states(items)
        if entries.isEmpty {
            items.forEach(item)
            try? context.save()
        } else {
            EntryUndo.record(name, context: context, undoManager: undoManager, touching: entries, change: {
                entries.forEach(entry)
                items.forEach(item)
                try? context.save()
            }, result: { entries })
        }
        let after = Self.states(items)
        if let undoManager, before != after {
            Self.register(name, restoring: before, other: after, context: context, undoManager: undoManager)
        }
    }

    private static func states(_ items: [PurchaseItem]) -> [UUID: ItemState] {
        Dictionary(items.map { ($0.uuid, ItemState(assignment: $0.assignment, taxLineRaw: $0.taxLineRaw)) },
                   uniquingKeysWith: { a, _ in a })
    }

    private static func register(_ name: String, restoring states: [UUID: ItemState], other: [UUID: ItemState],
                                 context: ModelContext, undoManager: UndoManager) {
        undoManager.registerUndo(withTarget: context) { context in
            MainActor.assumeIsolated {
                for (uuid, state) in states {
                    guard let item = try? context.fetch(FetchDescriptor<PurchaseItem>(predicate: #Predicate { $0.uuid == uuid })).first
                    else { continue }
                    item.assignment = state.assignment
                    item.taxLineRaw = state.taxLineRaw
                }
                try? context.save()
                register(name, restoring: other, other: states, context: context, undoManager: undoManager)
            }
        }
        undoManager.setActionName(name)
    }
}
