import Foundation
import SwiftData

/// Everything recorded for one vehicle in a period: its costs and trips, and the business's car and
/// truck expenses that have no vehicle yet. Which costs count comes from Schedule C itself.
struct VehicleActivity {
    struct Row: Identifiable {
        enum Kind { case cost, trip, unassigned }
        let id: PersistentIdentifier
        let kind: Kind
        let date: Date
        /// The type of cost, or the kind of trip.
        let type: String
        /// The payee, or the trip's purpose.
        let detail: String
        var memo = ""
        var account = ""
        var from = ""
        var to = ""
        var tenthMiles: Int?
        /// Positive for a cost, negative for a refund.
        var cents: Int?
        /// Why it isn't counted, or what to check.
        var note = ""
        var isCounted = true
        /// Items from Purchases have no vehicle setting.
        var isPurchaseItem = false
    }

    enum Show: String, CaseIterable, Identifiable {
        case everything = "Everything", costs = "Costs", trips = "Trips", unassigned = "No Vehicle"
        var id: String { rawValue }
    }

    private(set) var costs: [Row] = []
    private(set) var trips: [Row] = []
    private(set) var unassigned: [Row] = []

    var countedCents: Int { costs.filter(\.isCounted).reduce(0) { $0 + ($1.cents ?? 0) } }
    var uncounted: [Row] { costs.filter { !$0.isCounted } }
    var unassignedCents: Int { unassigned.reduce(0) { $0 + ($1.cents ?? 0) } }

    func rows(_ show: Show) -> [Row] {
        switch show {
        case .everything: (costs + trips).sorted { $0.date > $1.date }
        case .costs: costs
        case .trips: trips
        case .unassigned: unassigned
        }
    }

    init() {}

    @MainActor
    init(vehicle: Vehicle, range: ClosedRange<Date>, context: ModelContext) {
        trips = (vehicle.trips ?? []).filter { range.contains($0.date) }.map {
            Row(id: $0.persistentModelID, kind: .trip, date: $0.date, type: "\($0.kind.title) trip", detail: $0.purpose,
                from: $0.startPlace, to: $0.endPlace, tenthMiles: $0.tenthMiles)
        }
        .sorted { $0.date > $1.date }

        let report = vehicle.business.map { ScheduleCReport(business: $0, range: range, context: context) }
        let onScheduleC = Set(report?.vehicles.first { $0.id == vehicle.persistentModelID }?.items.map(\.id) ?? [])
        costs = (vehicle.entries ?? []).filter { !$0.isSplit && range.contains($0.date) }.map { e in
            let root = e.splitParent ?? e, kind = e.vehicleExpense ?? .other
            var row = Row(id: e.persistentModelID, kind: .cost, date: e.date, type: kind.title, detail: root.payee?.name ?? "",
                          memo: e.memo ?? root.memo ?? "", account: root.account?.name ?? "", cents: -e.amountCents)
            if !onScheduleC.contains(e.persistentModelID) {
                row.isCounted = false
                row.note = if e.isVoid { "Not counted: void" }
                    else if e.isPersonal { "Not counted: marked personal" }
                    else if e.effectiveBusiness?.uuid != vehicle.business?.uuid { "Not counted: in another business" }
                    else if e.isTransfer { "Not counted: transfer" }
                    else { "Not counted: itemized in Purchases" }
            } else if vehicle.usesStandardRate && kind != .parkingTolls {
                row.isCounted = false
                row.note = "Not counted: covered by the mileage rate"
            } else if !vehicle.wasInService(on: e.date) {
                row.note = "Check: before it was placed in service"
            }
            return row
        }
        .sorted { $0.date > $1.date }

        unassigned = (report?.lines[.carTruck]?.items ?? []).map {
            Row(id: $0.id, kind: .unassigned, date: $0.date, type: "No vehicle", detail: $0.payee,
                memo: $0.isPurchaseItem ? $0.category : $0.memo, account: $0.account, cents: $0.cents,
                note: $0.isPurchaseItem ? "Set in Purchases" : "", isPurchaseItem: $0.isPurchaseItem)
        }
        .sorted { $0.date > $1.date }
    }

    static func csv(_ rows: [Row], vehicle: String) -> String {
        let header = ["Vehicle", "Date", "Type", "Payee / Purpose", "From", "To", "Memo", "Account", "Miles", "Amount", "Note"]
        return ([header] + rows.map { r in
            [r.kind == .unassigned ? "" : vehicle, Day.string(r.date), r.type, r.detail, r.from, r.to, r.memo, r.account,
             r.tenthMiles.map { String(format: "%.1f", Double($0) / 10) } ?? "", r.cents.map { "\(Cents.decimal($0))" } ?? "", r.note]
        })
        .map(CSV.row).joined(separator: "\n") + "\n"
    }

    /// Assigns entries to `vehicle`, or changes their type of cost.
    @MainActor
    static func assign(_ entries: [Entry], to vehicle: Vehicle, as kind: VehicleExpense, in context: ModelContext, undoManager: UndoManager?) {
        change("Assign to Vehicle", entries, in: context, undoManager: undoManager) {
            $0.vehicle = vehicle
            $0.vehicleExpense = kind
        }
    }

    /// Takes entries off their vehicle. They stay in its business.
    @MainActor
    static func unassign(_ entries: [Entry], in context: ModelContext, undoManager: UndoManager?) {
        change("Remove from Vehicle", entries, in: context, undoManager: undoManager) {
            if $0.business == nil && !$0.isPersonal { $0.business = $0.effectiveBusiness }
            $0.vehicle = nil
            $0.vehicleExpense = nil
        }
    }

    @MainActor
    private static func change(_ name: String, _ entries: [Entry], in context: ModelContext, undoManager: UndoManager?, _ body: (Entry) -> Void) {
        // A split's lines are saved and undone with the transaction they belong to.
        let roots = Dictionary(entries.map { ($0.splitParent ?? $0) }.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a }).map(\.value)
        EntryUndo.record(name, context: context, undoManager: undoManager, touching: roots, change: {
            entries.forEach(body)
            try? context.save()
        }, result: { roots })
    }
}
