import Foundation
import SwiftData

/// A purchase that is, or could become, a depreciable asset: a register transaction, a line of a
/// split one, or an itemized purchase item.
struct AssetPurchase: Identifiable, Hashable {
    /// The transaction's or purchase item's own uuid, which the asset keeps to say what it came from.
    let id: UUID
    let model: PersistentIdentifier
    let isPurchaseItem: Bool
    let date: Date
    let payee: String
    let detail: String
    /// The business's share. A refund is negative.
    let cents: Int
    /// On the Equipment / asset purchase line already.
    let isEquipment: Bool

    var title: String { detail.nilIfBlank ?? payee.nilIfBlank ?? "Equipment" }

    /// How a purchase relates to the asset list.
    enum Status {
        case missing
        /// Not linked, but an asset with the same cost was placed in service around then.
        case looksLike(Asset)
        case linked(Asset)
    }

    /// Links by uuid first, then pairs what's left with an unlinked asset of the same cost, so a list
    /// imported from an accountant's schedule isn't reported as missing.
    static func statuses(_ purchases: [AssetPurchase], assets: [Asset]) -> [UUID: Status] {
        var bySource: [UUID: Asset] = [:]
        for a in assets { for id in a.sources { bySource[id] = a } }
        var free = assets.filter { $0.sources.isEmpty }
        var out: [UUID: Status] = [:]
        for p in purchases {
            if let a = bySource[p.id] {
                out[p.id] = .linked(a)
            } else if p.cents > 0, let i = free.firstIndex(where: { matches($0, p) }) {
                out[p.id] = .looksLike(free.remove(at: i))
            } else {
                out[p.id] = .missing
            }
        }
        return out
    }

    /// Schedules are often in whole dollars, and gear can go into service some time after it's bought.
    private static func matches(_ a: Asset, _ p: AssetPurchase) -> Bool {
        guard let placed = a.placedInService, abs(a.costCents - p.cents) <= 100 else { return false }
        return (Day.adding(.day, -31, to: p.date)...Day.adding(.day, 366, to: p.date)).contains(placed)
    }

    /// What the chosen transactions offer: their equipment lines when split, or the reviewed items of a
    /// linked purchase, since those are what Schedule C counts. Another business's and personal ones are left out.
    @MainActor
    static func from(_ entries: [Entry], business: Business, in context: ModelContext) -> [AssetPurchase] {
        let purchases = (try? context.fetch(FetchDescriptor<Purchase>())) ?? []
        let itemized = Dictionary(purchases.filter(\.hasReviewedItems).compactMap { p in p.entryUUID.map { ($0, p) } }, uniquingKeysWith: { a, _ in a })
        var out: [AssetPurchase] = []
        for e in entries where !e.isVoid {
            if let p = itemized[e.uuid] {
                out += p.sortedItems.filter { !$0.isHidden && !$0.returned && $0.businessUUID == business.uuid }
                    .map { AssetPurchase($0, vendor: p.vendor, date: e.date) }
                continue
            }
            for line in e.isSplit ? e.sortedSplits : [e] {
                guard !line.isPersonal, line.effectiveBusiness == nil || line.effectiveBusiness?.uuid == business.uuid,
                      !line.isTransfer || line.taxLine == .capitalPurchase else { continue }
                out.append(AssetPurchase(line))
            }
        }
        return out.sorted { $0.date < $1.date }
    }

    init(id: UUID, model: PersistentIdentifier, isPurchaseItem: Bool, date: Date, payee: String, detail: String, cents: Int, isEquipment: Bool) {
        (self.id, self.model, self.isPurchaseItem, self.date) = (id, model, isPurchaseItem, date)
        (self.payee, self.detail, self.cents, self.isEquipment) = (payee, detail, cents, isEquipment)
    }

    private init(_ e: Entry) {
        let root = e.splitParent ?? e
        self.init(id: e.uuid, model: e.persistentModelID, isPurchaseItem: false, date: e.date, payee: root.payee?.name ?? "",
                  detail: e.memo ?? root.memo ?? "", cents: -Self.share(e.amountCents, e.businessPercent),
                  isEquipment: e.effectiveTaxLine == .capitalPurchase)
    }

    private init(_ i: PurchaseItem, vendor: String, date: Date) {
        self.init(id: i.uuid, model: i.persistentModelID, isPurchaseItem: true, date: date, payee: vendor, detail: i.shortName,
                  cents: Self.share(i.amountCents, i.businessPercent), isEquipment: i.taxLine == .capitalPurchase)
    }

    private static func share(_ cents: Int, _ percent: Int) -> Int {
        Int((Double(cents) * Double(max(0, min(100, percent))) / 100).rounded())
    }

    /// Links the purchases to `asset`, and takes them off any expense line so they aren't deducted twice.
    @MainActor
    static func link(_ purchases: [AssetPurchase], to asset: Asset, business: Business, addingCost: Bool, in context: ModelContext) {
        for p in purchases {
            if p.isPurchaseItem {
                guard let i = context.model(for: p.model) as? PurchaseItem else { continue }
                i.taxLine = .capitalPurchase
            } else {
                guard let e = context.model(for: p.model) as? Entry else { continue }
                if e.effectiveBusiness == nil { e.business = business }
                if e.effectiveTaxLine != .capitalPurchase { e.taxLine = .capitalPurchase }
                e.vehicle = nil
                e.vehicleExpense = nil
            }
        }
        asset.sources.formUnion(purchases.map(\.id))
        if addingCost { asset.costCents += purchases.reduce(0) { $0 + $1.cents } }
        try? context.save()
    }
}

/// The first year's depreciation, as a planning figure only. The accountant's schedule replaces it.
enum FirstYearDepreciation: String, CaseIterable, Identifiable {
    case later, sevenYear, fiveYear, section179
    var id: String { rawValue }

    var title: String {
        switch self {
        case .later: "Enter it later"
        case .sevenYear: "7-year MACRS (14.29%)"
        case .fiveYear: "5-year MACRS (20%)"
        case .section179: "Section 179 (full cost)"
        }
    }

    var method: String {
        switch self {
        case .later: ""
        case .sevenYear: "7-yr MACRS, half-year"
        case .fiveYear: "5-yr MACRS, half-year"
        case .section179: "Section 179"
        }
    }

    var hint: String {
        switch self {
        case .later: "Nothing is deducted until you enter the amount in Assets."
        case .sevenYear: "Most equipment and furniture, including musical instruments and sound gear."
        case .fiveYear: "Computers and equipment used with them."
        case .section179: "The whole cost in the first year. It can't be more than your business income allows, and your accountant has to elect it on the return."
        }
    }

    /// First-year share from the half-year tables in IRS Publication 946.
    func cents(cost: Int) -> Int? {
        switch self {
        case .later: nil
        case .sevenYear: Int((Double(cost) * 0.1429).rounded())
        case .fiveYear: Int((Double(cost) * 0.20).rounded())
        case .section179: cost
        }
    }

    /// Whether over 40% of the year's cost was placed in service in its last quarter, which swaps the
    /// half-year rates for mid-quarter ones. Section 179 amounts don't count.
    static func isMidQuarter(assets: [Asset], adding cost: Int, placed: Date) -> Bool {
        let year = Day.year(of: placed), fourth = Day.date(year: year, month: 10, day: 1)
        let bought = assets.filter { $0.placedInService.map(Day.year(of:)) == year && !$0.method.contains("179") }
            .map { ($0.placedInService!, $0.costCents) } + [(placed, cost)]
        let total = bought.reduce(0) { $0 + $1.1 }
        let late = bought.filter { $0.0 >= fourth }.reduce(0) { $0 + $1.1 }
        return total > 0 && late * 10 > total * 4
    }
}
