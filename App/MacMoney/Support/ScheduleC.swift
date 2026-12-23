import Foundation
import SwiftData

/// Builds Schedule C figures for one business over a date range, from every account and from
/// itemized `PurchaseItem`s.
///
/// Amounts are reported as positive numbers for both income and expenses (refunds to an expense
/// line reduce it). Transfers between accounts are never income or expense and are skipped unless
/// a tax line was set on them explicitly.
///
/// When a `Purchase` is linked to a register `Entry` and has at least one reviewed item, its
/// itemized `PurchaseItem`s replace that linked charge in Schedule C so there is no double-counting,
/// and the items use the linked charge's date. Unlinked purchases use `purchase.chargeDate`.
struct ScheduleCReport {
    struct Item: Identifiable {
        let id: PersistentIdentifier
        /// The transaction's or purchase item's own uuid.
        let uuid: UUID
        let date: Date
        let account: String
        let payee: String
        let category: String
        let memo: String
        /// Business portion, positive = income for income lines / expense for expense lines.
        let cents: Int
        let percent: Int
        let vehicle: String?
        let tags: [String]
        let receiptFiles: [String]
        let isPurchaseItem: Bool
        let purchaseUUID: UUID?
    }

    struct UnreviewedPurchase: Identifiable {
        let id: UUID
        let date: Date
        let vendor: String
        let orderNumber: String
        let account: String
        let itemCount: Int
        let cents: Int
    }

    struct LineTotal: Identifiable {
        let line: TaxLine
        var cents: Int
        var items: [Item]
        var id: String { line.rawValue }
        /// After the meals 50% limit.
        var deductibleCents: Int { cents * line.deductiblePercent / 100 }
    }

    struct VehicleSummary: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let usesStandardRate: Bool
        let placedInService: Date?
        var businessTenths = 0
        var commutingTenths = 0
        var personalTenths = 0
        var odometerTotalMiles: Int?
        var expenses: [VehicleExpense: Int] = [:]
        var items: [Item] = []
        var standardMileageCents = 0
        var missingRateYears: [Int] = []

        var loggedTotalTenths: Int { businessTenths + commutingTenths + personalTenths }
        var totalTenths: Int { odometerTotalMiles.map { $0 * 10 } ?? loggedTotalTenths }
        var businessPercent: Double { totalTenths > 0 ? Double(businessTenths) / Double(totalTenths) : 0 }
        var totalExpenseCents: Int { expenses.values.reduce(0, +) }

        var reminder: String? { Vehicle.reminder(usesStandardRate: usesStandardRate, businessTenths: businessTenths, costs: expenses) }

        /// The amount that goes on line 9 (car and truck expenses).
        var line9Cents: Int {
            let parking = expenses[.parkingTolls] ?? 0
            if usesStandardRate { return standardMileageCents + parking }
            let other = totalExpenseCents - parking - (expenses[.lease] ?? 0)
            return Int((Double(other) * businessPercent).rounded()) + parking
        }

        /// Lease payments belong on line 20a (business share) under the actual-expense method.
        var line20aCents: Int {
            usesStandardRate ? 0 : Int((Double(expenses[.lease] ?? 0) * businessPercent).rounded())
        }
    }

    let business: String
    let businessUUID: UUID
    let range: ClosedRange<Date>
    let tagFilter: TagFilter
    var lines: [TaxLine: LineTotal] = [:]
    var vehicles: [VehicleSummary] = []
    /// Depreciation from the asset list for the tax years this report covers (line 13).
    struct AssetLine: Identifiable {
        let id: PersistentIdentifier
        let name: String
        let placedInService: Date?
        let costCents: Int
        let method: String
        let cents: Int
    }
    var assets: [AssetLine] = []
    /// Equipment purchases in the period, and whether each is in the asset list.
    var equipment: [AssetPurchase] = []
    var equipmentStatus: [UUID: AssetPurchase.Status] = [:]
    /// Equipment with no asset, so nothing is deducted for it.
    var missingAssets: [AssetPurchase] {
        equipment.filter { p in if case .missing = equipmentStatus[p.id], p.cents > 0 { true } else { false } }
    }
    var assetDepreciationCents: Int { assets.reduce(0) { $0 + $1.cents } }
    /// Business transactions or purchase items with no Schedule C line yet.
    var needsLine: [Item] = []
    /// Linked purchases on business accounts whose items haven't been reviewed yet.
    var unreviewedPurchases: [UnreviewedPurchase] = []

    func cents(_ line: TaxLine) -> Int {
        let base = lines[line]?.deductibleCents ?? 0
        switch line {
        case .carTruck: return base + vehicles.reduce(0) { $0 + $1.line9Cents }
        case .rentVehicles: return base + vehicles.reduce(0) { $0 + $1.line20aCents }
        case .depreciation: return base + assetDepreciationCents
        // Once a method is chosen, the worksheet replaces whatever was put on the line directly.
        case .homeOffice: return homeOffice.flatMap { $0.isChosen ? $0.line30Cents : nil } ?? base
        default: return base
        }
    }

    var grossReceipts: Int { cents(.grossReceipts) - cents(.returnsAllowances) }
    var costOfGoodsSold: Int { [TaxLine.cogsPurchases, .cogsLabor, .cogsMaterials, .cogsOther].reduce(0) { $0 + cents($1) } }
    var grossProfit: Int { grossReceipts - costOfGoodsSold }
    var grossIncome: Int { grossProfit + cents(.otherIncome) }
    /// Line 28, which leaves out the home office.
    var totalExpenses: Int { TaxLine.allCases.filter { $0.part == .expenses && $0 != .homeOffice }.reduce(0) { $0 + cents($1) } }
    /// Line 29. The home office deduction is limited by it.
    var tentativeProfit: Int { grossIncome - totalExpenses }
    var netProfit: Int { tentativeProfit - cents(.homeOffice) }
    /// Business use of the home, when the range is one full tax year and isn't filtered by tag.
    var homeOffice: HomeOfficeWorksheet?

    /// Part V detail: what makes up "Other expenses".
    var otherExpenseBreakdown: [(label: String, cents: Int)] {
        Dictionary(grouping: lines[.otherExpenses]?.items ?? [], by: { $0.category.isEmpty ? $0.payee : $0.category })
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.cents }) }
            .sorted { $0.cents > $1.cents }
    }

    @MainActor
    init(business: Business, range: ClosedRange<Date>, context: ModelContext, tagFilter: TagFilter = TagFilter()) {
        self.business = business.name
        self.businessUUID = business.uuid
        self.range = range
        self.tagFilter = tagFilter
        let lower = range.lowerBound, upper = range.upperBound
        let entries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.date >= lower && $0.date <= upper }))) ?? []
        let purchases = (try? context.fetch(FetchDescriptor<Purchase>())) ?? []
        let allTags = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
        let tagLookup = TagStore.lookup(allTags)
        let bid = business.persistentModelID
        let buuid = business.uuid
        let rates = MileageRates(AppSettings.current(in: context))

        // Resolve linked register entries for purchases (including charges just across the date boundary).
        var entryByUUID: [UUID: Entry] = [:]
        for e in entries where !e.isSplitLine { entryByUUID[e.uuid] = e }
        let missingLinkedUUIDs = Set(purchases.compactMap(\.entryUUID)).subtracting(entryByUUID.keys)
        if !missingLinkedUUIDs.isEmpty {
            for uuid in missingLinkedUUIDs {
                if let e = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.uuid == uuid })))?.first {
                    entryByUUID[uuid] = e
                }
            }
        }

        // Any linked purchase with at least one reviewed item replaces its register charge.
        var replacedEntryUUIDs = Set<UUID>()
        for p in purchases {
            guard let entryID = p.entryUUID else { continue }
            if p.hasReviewedItems {
                replacedEntryUUIDs.insert(entryID)
            } else if p.hasUnreviewedItems,
                      let e = entryByUUID[entryID],
                      !e.isVoid,
                      range.contains(e.date),
                      e.effectiveBusiness?.persistentModelID == bid,
                      tagFilter.matches(e.tags) {
                let visibleCount = (p.items ?? []).filter { !$0.isHidden }.count
                unreviewedPurchases.append(UnreviewedPurchase(
                    id: p.uuid, date: e.date, vendor: p.vendor, orderNumber: p.orderNumber,
                    account: e.account?.name ?? "", itemCount: visibleCount, cents: abs(e.amountCents)))
            }
        }
        unreviewedPurchases.sort { $0.date < $1.date }

        var vehicles: [PersistentIdentifier: VehicleSummary] = [:]
        if !tagFilter.isActive {
            for v in business.vehicles ?? [] {
                var s = VehicleSummary(id: v.persistentModelID, name: v.name, usesStandardRate: v.usesStandardRate, placedInService: v.placedInService)
                var missing = Set<Int>()
                for t in v.trips ?? [] where range.contains(t.date) {
                    switch t.kind {
                    case .business:
                        s.businessTenths += t.tenthMiles
                        if let value = rates.value(tenthMiles: t.tenthMiles, on: t.date) {
                            s.standardMileageCents += value
                        } else {
                            missing.insert(Day.year(of: t.date))
                        }
                    case .commuting: s.commutingTenths += t.tenthMiles
                    case .personal: s.personalTenths += t.tenthMiles
                    }
                }
                s.missingRateYears = missing.sorted()
                let years = Set([Day.year(of: lower), Day.year(of: upper)])
                if years.count == 1, let y = years.first, let total = v.yearTotals[String(y)] { s.odometerTotalMiles = total }
                vehicles[v.persistentModelID] = s
            }
        }

        for e in entries {
            guard !e.isVoid, !e.isSplit, e.effectiveBusiness?.persistentModelID == bid else { continue }
            let root = e.splitParent ?? e
            if replacedEntryUUIDs.contains(root.uuid) { continue }
            let explicitLine = e.taxLine
            if e.isTransfer && explicitLine == nil { continue }
            let effectiveTags = e.tags.isEmpty && e.splitParent != nil ? root.tags : e.tags
            if !tagFilter.matches(effectiveTags) { continue }

            let pct = max(0, min(100, e.businessPercent))
            let portion = Int((Double(e.amountCents) * Double(pct) / 100).rounded())
            let tagNames = TagCodec.sortedNames(for: effectiveTags, lookup: tagLookup)

            func item(_ cents: Int) -> Item {
                Item(id: e.persistentModelID, uuid: e.uuid, date: e.date, account: root.account?.name ?? "", payee: root.payee?.name ?? "",
                     category: e.category?.fullName ?? "", memo: e.memo ?? root.memo ?? "", cents: cents, percent: pct,
                     vehicle: e.vehicle?.name, tags: tagNames, receiptFiles: [], isPurchaseItem: false, purchaseUUID: nil)
            }

            // Vehicle costs feed the vehicle worksheet (line 9 / 20a) instead of a category line.
            if let v = e.vehicle, var s = vehicles[v.persistentModelID] {
                let kind = e.vehicleExpense ?? .other
                s.expenses[kind, default: 0] += -e.amountCents
                s.items.append(item(-e.amountCents))
                vehicles[v.persistentModelID] = s
                continue
            }

            guard let line = e.effectiveTaxLine else {
                needsLine.append(item(-portion))
                continue
            }
            let signed = line.part == .income ? portion : -portion
            // Returns are entered as money going out; show them positive on line 2.
            let cents = line == .returnsAllowances ? abs(portion) : signed
            lines[line, default: LineTotal(line: line, cents: 0, items: [])].cents += cents
            lines[line]?.items.append(item(cents))
        }

        // Itemized PurchaseItems for this business (using linked charge date when linked, else purchase.chargeDate).
        for p in purchases {
            let linked = p.entryUUID.flatMap { entryByUUID[$0] }
            if let linked, linked.isVoid { continue }
            let effectiveDate = linked?.date ?? p.chargeDate
            guard range.contains(effectiveDate) else { continue }
            let accountLabel = linked?.account?.name ?? "Unlinked purchase"
            for pi in p.sortedItems {
                guard !pi.isHidden, !pi.returned, pi.businessUUID == buuid else { continue }
                guard tagFilter.matches(pi.tags) else { continue }
                let pct = max(0, min(100, pi.businessPercent))
                let portion = Int((Double(pi.amountCents) * Double(pct) / 100).rounded())
                let tagNames = TagCodec.sortedNames(for: pi.tags, lookup: tagLookup)
                let memoParts = [pi.purpose, pi.notes].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                let receiptNames = (pi.files ?? []).map(\.name).sorted()
                let reportItem = Item(
                    id: pi.persistentModelID, uuid: pi.uuid, date: effectiveDate, account: accountLabel,
                    payee: p.vendor, category: pi.shortName, memo: memoParts.joined(separator: " · "),
                    cents: portion, percent: pct, vehicle: nil, tags: tagNames, receiptFiles: receiptNames,
                    isPurchaseItem: true, purchaseUUID: p.uuid)
                guard let line = pi.taxLine else {
                    needsLine.append(reportItem)
                    continue
                }
                lines[line, default: LineTotal(line: line, cents: 0, items: [])].cents += portion
                lines[line]?.items.append(reportItem)
            }
        }

        for line in lines.keys {
            lines[line]?.items.sort { $0.date < $1.date }
        }
        equipment = (lines[.capitalPurchase]?.items ?? []).map {
            AssetPurchase(id: $0.uuid, model: $0.id, isPurchaseItem: $0.isPurchaseItem, date: $0.date, payee: $0.payee,
                          detail: $0.isPurchaseItem ? $0.category : $0.memo, cents: $0.cents, isEquipment: true)
        }
        if !equipment.isEmpty {
            equipmentStatus = AssetPurchase.statuses(equipment, assets: Asset.all(for: business, in: context))
        }
        self.vehicles = vehicles.values.sorted { $0.name < $1.name }
        if !tagFilter.isActive {
            assets = Asset.all(for: business, in: context).compactMap { a in
                let cents = a.depreciationCents(in: range)
                return cents == 0 ? nil : AssetLine(id: a.persistentModelID, name: a.name, placedInService: a.placedInService,
                                                    costCents: a.costCents,
                                                    method: a.isEstimated(in: range) ? "\(a.method) (estimate)".trimmingCharacters(in: .whitespaces) : a.method,
                                                    cents: cents)
            }
        }
        needsLine.sort { $0.date < $1.date }
        if !tagFilter.isActive, let year = HomeOfficeWorksheet.fullYear(range) {
            let setup = business.homeOffice(year)
            let found = HomeOfficeWorksheet.collect(setup, business: business, entries: entries, purchases: purchases, range: range,
                                                    linked: entryByUUID, replaced: replacedEntryUUIDs)
            homeOffice = HomeOfficeWorksheet(year: year, setup: setup, tentativeProfit: tentativeProfit, bills: found.bills, conflicts: found.conflicts)
        }
    }

    func csv() -> String {
        var out = [CSV.row(["Schedule C", business, "\(Day.string(range.lowerBound)) – \(Day.string(range.upperBound))"]), ""]
        out.append(CSV.row(["Line", "Description", "Amount"]))
        for line in TaxLine.allCases where cents(line) != 0 && line != .homeOffice {
            out.append(CSV.row([line.rawValue, line.title, "\(Cents.decimal(cents(line)))"]))
        }
        out.append(CSV.row(["7", "Gross income", "\(Cents.decimal(grossIncome))"]))
        out.append(CSV.row(["28", "Total expenses", "\(Cents.decimal(totalExpenses))"]))
        out.append(CSV.row(["29", "Tentative profit (loss)", "\(Cents.decimal(tentativeProfit))"]))
        out.append(CSV.row(["30", TaxLine.homeOffice.title, "\(Cents.decimal(cents(.homeOffice)))"]))
        out.append(CSV.row(["31", "Net profit (loss)", "\(Cents.decimal(netProfit))"]))
        for v in vehicles {
            out.append("")
            out.append(CSV.row(["Vehicle", v.name, v.usesStandardRate ? "Standard mileage rate" : "Actual expenses"]))
            out.append(CSV.row(["", "Business miles", String(format: "%.1f", Double(v.businessTenths) / 10)]))
            out.append(CSV.row(["", "Commuting miles", String(format: "%.1f", Double(v.commutingTenths) / 10)]))
            out.append(CSV.row(["", "Other miles", String(format: "%.1f", Double(v.totalTenths - v.businessTenths - v.commutingTenths) / 10)]))
            for (k, c) in v.expenses.sorted(by: { $0.key.title < $1.key.title }) {
                out.append(CSV.row(["", k.title, "\(Cents.decimal(c))"]))
            }
            out.append(CSV.row(["", "Line 9 amount", "\(Cents.decimal(v.line9Cents))"]))
        }
        if let h = homeOffice, h.isChosen {
            out.append("")
            out.append(CSV.row(["Business use of home (line 30)"]))
            out += h.summary.map { CSV.row(["", $0.label, $0.value]) }
        }
        if !assets.isEmpty {
            out.append("")
            out.append(CSV.row(["Depreciation (line 13)", "Placed in service", "Cost", "Method", "Amount"]))
            for a in assets {
                out.append(CSV.row([a.name, Day.string(a.placedInService), "\(Cents.decimal(a.costCents))", a.method, "\(Cents.decimal(a.cents))"]))
            }
        }
        out.append("")
        out.append(CSV.row(["Detail: Line", "Date", "Account", "Payee", "Category / Item", "Memo", "Tags", "Business %", "Amount"]))
        for line in TaxLine.allCases {
            for i in lines[line]?.items ?? [] {
                out.append(CSV.row([line.rawValue, Day.string(i.date), i.account, i.payee, i.category, i.memo, i.tags.joined(separator: ", "), "\(i.percent)", "\(Cents.decimal(i.cents))"]))
            }
        }
        for v in vehicles {
            for i in v.items {
                out.append(CSV.row(["9 (\(v.name))", Day.string(i.date), i.account, i.payee, i.category, i.memo, i.tags.joined(separator: ", "), "\(i.percent)", "\(Cents.decimal(i.cents))"]))
            }
        }
        for i in needsLine {
            out.append(CSV.row(["NEEDS LINE", Day.string(i.date), i.account, i.payee, i.category, i.memo, i.tags.joined(separator: ", "), "\(i.percent)", "\(Cents.decimal(i.cents))"]))
        }
        return out.joined(separator: "\n") + "\n"
    }
}
