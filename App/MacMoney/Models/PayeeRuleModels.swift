import Foundation
import SwiftData

/// Saved rule that maps a payee (exact name or contains pattern) to a Business / Personal status,
/// optional Schedule C line, business-use %, and custom tags.
///
/// Rules auto-apply to newly imported bank transactions and can be run on demand against unreviewed
/// entries, while never overwriting already-reviewed transactions. Stored in the SQLite data file
/// so backups carry it and older backups without `ZPAYEERULE` migrate cleanly.
@Model
final class PayeeRule {
    var uuid: UUID = UUID()
    var payeePattern: String = ""
    /// True = exact case-insensitive payee name; false = substring match on payee or bank description.
    var matchExact: Bool = true
    var businessUUID: UUID?
    var isPersonal: Bool = false
    var taxLineRaw: String?
    var businessPercent: Int = 100
    var tagUUIDs: String?
    /// A vehicle of the rule's business, and the type of cost. Replaces the tax line and business %.
    var vehicleUUID: UUID?
    var vehicleExpenseRaw: String?
    var isEnabled: Bool = true
    var notes: String = ""
    var created: Date = Date()

    init(payeePattern: String) {
        self.payeePattern = payeePattern
    }

    var vehicleExpense: VehicleExpense? {
        get { vehicleExpenseRaw.flatMap(VehicleExpense.init) }
        set { vehicleExpenseRaw = newValue?.rawValue }
    }

    var taxLine: TaxLine? {
        get { taxLineRaw.flatMap(TaxLine.init(rawValue:)) }
        set { taxLineRaw = newValue?.rawValue }
    }

    var tags: Set<UUID> {
        get { TagCodec.decode(tagUUIDs) }
        set { tagUUIDs = TagCodec.encode(newValue) }
    }

    var assignment: PurchaseItem.Assignment {
        get {
            if let id = businessUUID { return .business(id) }
            return isPersonal ? .personal : .untagged
        }
        set {
            switch newValue {
            case .untagged:
                businessUUID = nil
                isPersonal = false
            case .personal:
                businessUUID = nil
                isPersonal = true
            case .business(let id):
                businessUUID = id
                isPersonal = false
            }
        }
    }
}

/// Shared Business / Review status filter for Checking & Credit Card registers, Find, and Payees.
enum BusinessReviewFilter: Hashable {
    case all
    case unreviewed
    case anyBusiness
    case business(UUID)
    case personal
    case missingTaxLine

    func matches(_ row: EntryRow) -> Bool {
        switch self {
        case .all: return true
        case .unreviewed:
            return !row.isTransfer && !row.isVoid && row.businessUUID == nil && !row.isPersonal
        case .anyBusiness:
            return row.businessUUID != nil && !row.isPersonal
        case .business(let id):
            return row.businessUUID == id && !row.isPersonal
        case .personal:
            return row.isPersonal
        case .missingTaxLine:
            return !row.isTransfer && !row.isVoid && row.businessUUID != nil && !row.isPersonal && row.taxLine.isEmpty
        }
    }
}

@MainActor
enum PayeeRuleEngine {
    static func matches(_ rule: PayeeRule, entry: Entry) -> Bool {
        let pattern = rule.payeePattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rule.isEnabled, !pattern.isEmpty else { return false }
        let payee = (entry.payee?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rule.matchExact {
            return payee.caseInsensitiveCompare(pattern) == .orderedSame
        }
        let needle = pattern.lowercased()
        return payee.lowercased().contains(needle) || (entry.bankDescription ?? "").lowercased().contains(needle)
    }

    /// True when an entry has no explicit business/personal decision and doesn't inherit a business account.
    static func isUnreviewed(_ entry: Entry) -> Bool {
        !entry.isVoid && !entry.isSplitLine && !entry.isTransfer && entry.business == nil && !entry.isPersonal && entry.account?.business == nil
    }

    /// Applies `rule` to `entry` without overwriting any existing business/personal decision.
    /// Returns true if any field on `entry` changed.
    @discardableResult
    static func apply(_ rule: PayeeRule, to entry: Entry, businessesByUUID: [UUID: Business]) -> Bool {
        guard matches(rule, entry: entry) else { return false }
        var changed = false

        // A vehicle's rule covers only the time it's in use: earlier costs belong to another vehicle.
        var car: Vehicle?
        if rule.vehicleUUID != nil {
            guard let v = vehicle(for: rule, businessesByUUID: businessesByUUID), v.isActive, v.wasInService(on: entry.date) else { return false }
            car = v
        }

        // Only set Business / Personal when the entry hasn't been reviewed yet.
        if entry.business == nil && !entry.isPersonal && entry.account?.business == nil {
            if let bid = rule.businessUUID, let biz = businessesByUUID[bid] {
                entry.business = biz
                entry.isPersonal = false
                if car == nil && entry.businessPercent == 100 && rule.businessPercent != 100 {
                    entry.businessPercent = rule.businessPercent
                }
                changed = true
            } else if rule.isPersonal {
                entry.business = nil
                entry.isPersonal = true
                changed = true
            }
        }

        if let car, canTake(car, entry) {
            entry.vehicle = car
            entry.vehicleExpense = rule.vehicleExpense ?? .other
            changed = true
        }

        // Fill tax line if missing and the entry counts toward a business.
        if car == nil, entry.effectiveBusiness != nil, entry.taxLine == nil, let line = rule.taxLine {
            entry.taxLine = line
            changed = true
        }

        // Add any tags from the rule without removing existing tags.
        let ruleTags = rule.tags
        if !ruleTags.isEmpty && !ruleTags.isSubset(of: entry.tags) {
            entry.tags = entry.tags.union(ruleTags)
            changed = true
        }
        return changed
    }

    static func vehicle(for rule: PayeeRule, businessesByUUID: [UUID: Business]) -> Vehicle? {
        guard let id = rule.vehicleUUID, let business = rule.businessUUID.flatMap({ businessesByUUID[$0] }) else { return nil }
        return business.vehicles?.first { $0.uuid == id }
    }

    /// Whether `entry` is a cost of the vehicle's business that no one has put anywhere else.
    /// The lines of a split transaction are assigned by hand.
    private static func canTake(_ car: Vehicle, _ entry: Entry) -> Bool {
        entry.vehicle == nil && entry.taxLine == nil && !entry.isSplit && entry.effectiveBusiness?.uuid == car.business?.uuid
    }

    /// Runs all enabled rules against newly imported entries (does not call `save`; caller saves).
    @discardableResult
    static func applyEnabledRules(to entries: [Entry], in context: ModelContext) -> Int {
        let rules = ((try? context.fetch(FetchDescriptor<PayeeRule>())) ?? []).filter(\.isEnabled)
        guard !rules.isEmpty else { return 0 }
        let businesses = (try? context.fetch(FetchDescriptor<Business>())) ?? []
        let byUUID = Dictionary(businesses.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        var updated = 0
        for e in entries where !e.isVoid && !e.isSplitLine && !e.isTransfer {
            for r in rules where apply(r, to: e, businessesByUUID: byUUID) {
                updated += 1
                break
            }
        }
        return updated
    }

    /// Runs all enabled rules across all unreviewed entries (optionally within `range`). Rules with a
    /// vehicle also fill it in on entries already in its business that have no vehicle or tax line set.
    /// Never overwrites already-reviewed entries.
    @discardableResult
    static func runAllRules(in context: ModelContext, range: ClosedRange<Date>? = nil, undoManager: UndoManager? = nil) -> Int {
        let rules = ((try? context.fetch(FetchDescriptor<PayeeRule>())) ?? []).filter(\.isEnabled)
        guard !rules.isEmpty else { return 0 }
        let businesses = (try? context.fetch(FetchDescriptor<Business>())) ?? []
        let byUUID = Dictionary(businesses.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        let allEntries: [Entry]
        if let range {
            let lo = range.lowerBound, hi = range.upperBound
            allEntries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.date >= lo && $0.date <= hi }))) ?? []
        } else {
            allEntries = (try? context.fetch(FetchDescriptor<Entry>())) ?? []
        }
        let candidates = allEntries.filter { entry in
            if entry.isVoid || entry.isSplitLine || entry.isTransfer { return false }
            let open = isUnreviewed(entry)
            return rules.contains { rule in
                if let car = vehicle(for: rule, businessesByUUID: byUUID) {
                    return (open || canTake(car, entry)) && car.isActive && car.wasInService(on: entry.date) && matches(rule, entry: entry)
                }
                return open && rule.vehicleUUID == nil && matches(rule, entry: entry)
            }
        }
        guard !candidates.isEmpty else { return 0 }
        var count = 0
        EntryUndo.record("Run Payee Rules", context: context, undoManager: undoManager, touching: candidates, change: {
            for e in candidates {
                for r in rules where apply(r, to: e, businessesByUUID: byUUID) {
                    count += 1
                    break
                }
            }
            try? context.save()
        }, result: { candidates })
        return count
    }

    /// One-click helper: copies `sample`'s business/personal decision, tax line, business %, and tags
    /// to every other unreviewed transaction with the same payee (undoable in one ⌘Z).
    @discardableResult
    static func applyToUnreviewedSamePayee(from sample: Entry, in context: ModelContext, undoManager: UndoManager? = nil) -> Int {
        guard let payeeName = sample.payee?.name.trimmingCharacters(in: .whitespacesAndNewlines), !payeeName.isEmpty else { return 0 }
        let targetBusiness = sample.effectiveBusiness
        let targetPersonal = sample.isPersonal
        let targetLine = sample.taxLine
        let targetPercent = sample.businessPercent
        let targetTags = sample.tags
        let targetVehicle = sample.vehicle, targetExpense = sample.vehicleExpense
        guard targetBusiness != nil || targetPersonal || targetLine != nil || !targetTags.isEmpty else { return 0 }

        let all = (try? context.fetch(FetchDescriptor<Entry>())) ?? []
        let targets = all.filter { e in
            guard e.uuid != sample.uuid, isUnreviewed(e), targetVehicle?.wasInService(on: e.date) ?? true else { return false }
            let n = (e.payee?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return n.caseInsensitiveCompare(payeeName) == .orderedSame
        }
        guard !targets.isEmpty else { return 0 }
        EntryUndo.record("Apply “\(payeeName)” to Unreviewed", context: context, undoManager: undoManager, touching: targets, change: {
            for e in targets {
                if let targetBusiness {
                    e.business = targetBusiness
                    e.isPersonal = false
                    e.businessPercent = targetPercent
                    if e.taxLine == nil { e.taxLine = targetLine }
                    if let targetVehicle, e.vehicle == nil, !e.isSplit {
                        e.vehicle = targetVehicle
                        e.vehicleExpense = targetExpense ?? .other
                    }
                } else if targetPersonal {
                    e.business = nil
                    e.isPersonal = true
                }
                if !targetTags.isEmpty {
                    e.tags = e.tags.union(targetTags)
                }
            }
            try? context.save()
        }, result: { targets })
        return targets.count
    }

    /// Creates or updates a saved `PayeeRule` based on an example transaction.
    @discardableResult
    static func saveRule(from sample: Entry, in context: ModelContext) -> PayeeRule? {
        guard let payeeName = sample.payee?.name.trimmingCharacters(in: .whitespacesAndNewlines), !payeeName.isEmpty else { return nil }
        let existing = ((try? context.fetch(FetchDescriptor<PayeeRule>())) ?? []).first {
            $0.matchExact && $0.payeePattern.caseInsensitiveCompare(payeeName) == .orderedSame
        }
        let rule = existing ?? {
            let r = PayeeRule(payeePattern: payeeName)
            context.insert(r)
            return r
        }()
        rule.payeePattern = payeeName
        rule.matchExact = true
        rule.isEnabled = true
        if let b = sample.effectiveBusiness {
            rule.businessUUID = b.uuid
            rule.isPersonal = false
            rule.taxLine = sample.taxLine
            rule.businessPercent = sample.businessPercent
        } else if sample.isPersonal {
            rule.businessUUID = nil
            rule.isPersonal = true
            rule.taxLine = nil
            rule.businessPercent = 100
        }
        rule.vehicleUUID = sample.isPersonal ? nil : sample.vehicle?.uuid
        rule.vehicleExpense = rule.vehicleUUID == nil ? nil : (sample.vehicleExpense ?? .other)
        rule.tags = sample.tags
        try? context.save()
        return rule
    }
}

private extension Array where Element == Entry {
    func nilIfUnused(allEntries: [Entry], rules: [PayeeRule]) -> [Entry] { self }
}
