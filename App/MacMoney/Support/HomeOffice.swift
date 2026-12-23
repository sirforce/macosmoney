import Foundation
import SwiftData

/// How a business uses the home in one tax year: the rooms, the bills to share, and the method.
/// Stored as JSON on `Business`, one per year, so a past year keeps the figures it was filed with.
struct HomeOfficeYear: Codable, Hashable {
    enum Method: String, Codable, CaseIterable, Identifiable {
        case undecided, simplified, regular
        var id: String { rawValue }
        var title: String {
            switch self {
            case .undecided: "Not chosen yet"
            case .simplified: "Simplified ($5 per sq ft)"
            case .regular: "Regular (Form 8829)"
            }
        }
    }

    /// What a bill is, named for its line on Form 8829.
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case utilities, insurance, repairs, rent, mortgageInterest, realEstateTaxes, other, leaveOut
        var id: String { rawValue }

        var title: String {
            switch self {
            case .utilities: "Utilities"
            case .insurance: "Insurance"
            case .repairs: "Repairs and maintenance"
            case .rent: "Rent"
            case .mortgageInterest: "Mortgage interest"
            case .realEstateTaxes: "Real estate taxes"
            case .other: "Other (HOA…)"
            case .leaveOut: "Leave out"
            }
        }

        /// Form 8829 line. Interest and taxes move to 16 and 17 with the standard deduction.
        func line(itemizes: Bool) -> String {
            switch self {
            case .mortgageInterest: itemizes ? "10" : "16"
            case .realEstateTaxes: itemizes ? "11" : "17"
            case .insurance: "18"
            case .rent: "19"
            case .repairs: "20"
            case .utilities: "21"
            case .other: "22"
            case .leaveOut: "—"
            }
        }

        var isInterestOrTax: Bool { self == .mortgageInterest || self == .realEstateTaxes }

        /// A first guess from a category or payee name; the person can change it.
        static func guess(_ name: String) -> Kind {
            let n = name.lowercased()
            func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
            if has("property tax", "real estate tax") { return .realEstateTaxes }
            // A whole mortgage payment is mostly principal, which is never deducted.
            if has("mortgage") { return has("interest") && !has("payment") ? .mortgageInterest : .leaveOut }
            if has("insurance") { return .insurance }
            if has("homeowner", "hoa", "association", "security") { return .other }
            if has("repair", "maintenance") { return .repairs }
            if has("electric", "power", "water", "sewer", "gas", "oil", "heat", "trash", "utilit", "internet", "cable") { return .utilities }
            if n.split(whereSeparator: { !$0.isLetter }).contains("rent") { return .rent }
            return .other
        }
    }

    struct Space: Codable, Hashable, Identifiable {
        var id = UUID()
        var name = ""
        /// Square feet used only for the business.
        var sqFt = 0
        /// The whole area of a garage or outbuilding that isn't in the home's square feet, added to
        /// the total so both sides of the percentage cover the same places.
        var addedSqFt = 0
        /// Off keeps a space on the list without counting it, such as while waiting on an accountant.
        var isIncluded = true
    }

    var method = Method.undecided
    var homeSqFt = 0
    var spaces: [Space] = []
    /// Transactions and purchase items with this tag are the home's bills.
    var tagUUID: UUID?
    /// Bills that aren't what `Kind.guess` says, by group name.
    var kinds: [String: Kind] = [:]
    /// Groups that are only for the business space, so all of the cost counts.
    var directGroups: Set<String> = []
    /// Whole-home amounts from year-end statements rather than transactions.
    var mortgageInterestCents = 0
    var realEstateTaxCents = 0
    var insuranceCents = 0
    /// Form 8829 line 42: already the business share.
    var depreciationCents = 0
    /// Interest and property tax are on Schedule A, instead of the standard deduction.
    var itemizes = false
    var carriedOperatingCents = 0
    var carriedDepreciationCents = 0

    init() {}

    /// Missing values keep their defaults, so settings saved by another version still open.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        method = read(.method, .undecided)
        homeSqFt = read(.homeSqFt, 0)
        spaces = read(.spaces, [])
        tagUUID = try? c.decodeIfPresent(UUID.self, forKey: .tagUUID)
        kinds = read(.kinds, [:])
        directGroups = read(.directGroups, [])
        mortgageInterestCents = read(.mortgageInterestCents, 0)
        realEstateTaxCents = read(.realEstateTaxCents, 0)
        insuranceCents = read(.insuranceCents, 0)
        depreciationCents = read(.depreciationCents, 0)
        itemizes = read(.itemizes, false)
        carriedOperatingCents = read(.carriedOperatingCents, 0)
        carriedDepreciationCents = read(.carriedDepreciationCents, 0)
    }

    var isEmpty: Bool { self == HomeOfficeYear() }
    var officeSqFt: Int { spaces.filter(\.isIncluded).reduce(0) { $0 + max(0, $1.sqFt) } }
    var totalSqFt: Int { homeSqFt + spaces.filter(\.isIncluded).reduce(0) { $0 + max(0, $1.addedSqFt) } }
    /// Form 8829 line 7, as a fraction.
    var businessShare: Double { homeSqFt > 0 ? min(1, Double(officeSqFt) / Double(totalSqFt)) : 0 }

    /// The same rooms and bills for another year. Yearly amounts, carryovers and the method start over.
    var copiedForNewYear: HomeOfficeYear {
        var y = self
        y.method = .undecided
        (y.mortgageInterestCents, y.realEstateTaxCents, y.insuranceCents, y.depreciationCents) = (0, 0, 0, 0)
        (y.carriedOperatingCents, y.carriedDepreciationCents) = (0, 0)
        return y
    }
}

extension Business {
    var homeOfficeYears: [String: HomeOfficeYear] {
        get { (try? JSONDecoder().decode([String: HomeOfficeYear].self, from: Data(homeOfficeJSON.utf8))) ?? [:] }
        set { homeOfficeJSON = newValue.isEmpty ? "" : String(decoding: (try? JSONEncoder().encode(newValue)) ?? Data(), as: UTF8.self) }
    }

    func homeOffice(_ year: Int) -> HomeOfficeYear { homeOfficeYears[String(year)] ?? HomeOfficeYear() }

    func setHomeOffice(_ value: HomeOfficeYear, year: Int) {
        var all = homeOfficeYears
        all[String(year)] = value.isEmpty ? nil : value
        homeOfficeYears = all
    }

    /// The most recent earlier year with home office details, to start a new year from.
    func homeOfficeYear(before year: Int) -> Int? { homeOfficeYears.keys.compactMap(Int.init).filter { $0 < year }.max() }
}

/// Business use of the home for one business and tax year (Schedule C line 30), figured both ways:
/// the simplified method, and Form 8829's Part II with its limit and carryovers.
struct HomeOfficeWorksheet {
    static let simplifiedMaxSqFt = 300
    static let simplifiedCentsPerSqFt = 5_00

    struct Bill: Identifiable {
        let id: PersistentIdentifier
        let date: Date
        let payee: String
        let group: String
        let account: String
        let cents: Int
        let isPurchaseItem: Bool
    }

    struct Group: Identifiable {
        let name: String
        let kind: HomeOfficeYear.Kind
        let isDirect: Bool
        let count: Int
        let cents: Int
        let businessCents: Int
        var id: String { name }
        /// Without the parent category, for lists.
        var shortName: String { name.components(separatedBy: " : ").last ?? name }
    }

    /// Form 8829 Part II, before and after the limit.
    struct Regular {
        /// Deducted even in a loss: interest and taxes that are on Schedule A anyway (line 14).
        var interestAndTaxes = 0
        /// Lines 24 to 26, including last year's carryover.
        var operating = 0
        var allowedOperating = 0
        var depreciation = 0
        var allowedDepreciation = 0
        var beforeLimit: Int { interestAndTaxes + operating + depreciation }
        var allowed: Int { interestAndTaxes + allowedOperating + allowedDepreciation }
        var carryOperating: Int { max(0, operating - allowedOperating) }
        var carryDepreciation: Int { max(0, depreciation - allowedDepreciation) }
    }

    let year: Int
    let setup: HomeOfficeYear
    /// Schedule C line 29, profit before the home office. The deduction is limited by it.
    let tentativeProfit: Int
    let bills: [Bill]
    /// Tagged, but already counted on another line or for another business, so left out here.
    let conflicts: [Bill]
    let groups: [Group]
    let regular: Regular

    var simplifiedSqFt: Int { min(setup.officeSqFt, Self.simplifiedMaxSqFt) }
    var simplifiedBeforeLimit: Int { simplifiedSqFt * Self.simplifiedCentsPerSqFt }
    var simplifiedAllowed: Int { min(simplifiedBeforeLimit, max(0, tentativeProfit)) }
    var isChosen: Bool { setup.method != .undecided }

    func allowed(_ method: HomeOfficeYear.Method) -> Int {
        switch method {
        case .undecided: 0
        case .simplified: simplifiedAllowed
        case .regular: regular.allowed
        }
    }
    var line30Cents: Int { allowed(setup.method) }
    var conflictCents: Int { conflicts.reduce(0) { $0 + $1.cents } }

    init(year: Int, setup: HomeOfficeYear, tentativeProfit: Int, bills: [Bill], conflicts: [Bill] = []) {
        self.year = year
        self.setup = setup
        self.tentativeProfit = tentativeProfit
        self.bills = bills.sorted { $0.date > $1.date }
        self.conflicts = conflicts.sorted { $0.date > $1.date }
        let share = setup.businessShare

        var groups = Dictionary(grouping: bills, by: \.group).map { name, bills in
            let kind = setup.kinds[name] ?? .guess(name), direct = setup.directGroups.contains(name)
            let cents = bills.reduce(0) { $0 + $1.cents }
            let business = kind == .leaveOut ? 0 : direct ? cents : Int((Double(cents) * share).rounded())
            return Group(name: name, kind: kind, isDirect: direct, count: bills.count, cents: cents, businessCents: business)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for (name, kind, cents) in [("Mortgage interest (Form 1098)", HomeOfficeYear.Kind.mortgageInterest, setup.mortgageInterestCents),
                                    ("Real estate taxes (entered)", .realEstateTaxes, setup.realEstateTaxCents),
                                    ("Home insurance (entered)", .insurance, setup.insuranceCents)] where cents != 0 {
            groups.append(Group(name: name, kind: kind, isDirect: false, count: 0, cents: cents,
                                businessCents: Int((Double(cents) * share).rounded())))
        }
        self.groups = groups

        var r = Regular()
        for g in groups {
            if g.kind.isInterestOrTax && setup.itemizes { r.interestAndTaxes += g.businessCents } else { r.operating += g.businessCents }
        }
        r.operating += setup.carriedOperatingCents
        r.depreciation = setup.depreciationCents + setup.carriedDepreciationCents
        let afterInterest = max(0, tentativeProfit - r.interestAndTaxes)              // line 15
        r.allowedOperating = min(afterInterest, r.operating)                          // line 27
        r.allowedDepreciation = min(max(0, afterInterest - r.allowedOperating), r.depreciation) // line 33
        regular = r
    }

    /// Things that would leave the deduction wrong or missing.
    var reminders: [String] {
        var out: [String] = []
        if !conflicts.isEmpty {
            out.append("\(conflicts.count) tagged \(conflicts.count == 1 ? "bill is" : "bills are") already assigned to a business on another line (\(Cents.string(conflictCents))), so not counted here. To share \(conflicts.count == 1 ? "it" : "them") as home costs, clear the business or use line 30.")
        }
        if setup.isEmpty { return out }
        if setup.officeSqFt == 0 { out.append("Enter the square feet of each space used only for the business.") }
        if setup.homeSqFt == 0 { out.append("Enter the home's total square feet.") }
        if setup.homeSqFt > 0 && setup.officeSqFt > setup.totalSqFt { out.append("The business spaces are larger than the home. Check the square feet.") }
        for s in setup.spaces where s.isIncluded && s.addedSqFt > 0 && s.addedSqFt < s.sqFt {
            out.append("\(s.name.nilIfBlank ?? "A space") uses more square feet than the building it's in.")
        }
        if !isChosen && setup.officeSqFt > 0 { out.append("Nothing is on line 30 until you choose a method.") }
        if isChosen && tentativeProfit <= 0 {
            out.append("The business shows no profit before this deduction, so \(setup.method == .simplified ? "nothing is allowed, and the simplified method doesn't carry it forward" : "only interest and taxes on Schedule A are allowed; the rest carries to \(String(year + 1))").")
        }
        return out
    }

    /// The figures behind line 30, for Schedule C, the exports and the accountant's summary.
    var summary: [(label: String, value: String)] {
        var out = [("Method", setup.method.title), ("Home, total square feet", setup.totalSqFt.formatted())]
        out += setup.spaces.filter(\.isIncluded).map { s in
            ("\(s.name.nilIfBlank ?? "Business space"), square feet",
             s.sqFt.formatted() + (s.addedSqFt > 0 ? " (of \(s.addedSqFt.formatted()) added to the home)" : ""))
        }
        out += [("Business share", Self.percent(setup.businessShare)), ("Line 29, tentative profit", Cents.string(tentativeProfit))]
        switch setup.method {
        case .undecided: break
        case .simplified:
            out.append(("\(simplifiedSqFt) sq ft × $5", Cents.string(simplifiedBeforeLimit)))
        case .regular:
            for g in groups where g.kind != .leaveOut {
                out.append(("8829 line \(g.kind.line(itemizes: setup.itemizes)) · \(g.name)\(g.isDirect ? " (business space only)" : "")",
                            "\(Cents.string(g.businessCents)) of \(Cents.string(g.cents))"))
            }
            for (label, cents) in [("8829 line 25 · Carried from last year", setup.carriedOperatingCents),
                                   ("8829 line 30 · Depreciation of the home", setup.depreciationCents),
                                   ("8829 line 31 · Depreciation carried from last year", setup.carriedDepreciationCents),
                                   ("8829 line 43 · Carries to \(String(year + 1))", regular.carryOperating),
                                   ("8829 line 44 · Depreciation carries to \(String(year + 1))", regular.carryDepreciation)] where cents != 0 {
                out.append((label, Cents.string(cents)))
            }
        }
        out.append(("Line 30 amount", Cents.string(line30Cents)))
        return out
    }

    static func percent(_ share: Double) -> String { String(format: "%.2f%%", share * 100) }

    func csv(business: String) -> String {
        var out = [CSV.row(["Business use of home", business, String(year)]), ""]
        out += summary.map { CSV.row([$0.label, $0.value]) }
        out += ["", CSV.row(["Compare", "Before the limit", "Allowed"]),
                CSV.row(["Simplified", "\(Cents.decimal(simplifiedBeforeLimit))", "\(Cents.decimal(simplifiedAllowed))"]),
                CSV.row(["Regular (Form 8829)", "\(Cents.decimal(regular.beforeLimit))", "\(Cents.decimal(regular.allowed))"])]
        out += ["", CSV.row(["Home cost", "Form 8829 line", "Type", "Applies to", "Payments", "Total", "Business share"])]
        out += groups.map {
            CSV.row([$0.name, $0.kind.line(itemizes: setup.itemizes), $0.kind.title, $0.isDirect ? "Business space only" : "Whole home",
                     "\($0.count)", "\(Cents.decimal($0.cents))", "\(Cents.decimal($0.businessCents))"])
        }
        out += ["", CSV.row(["Date", "Payee", "Home cost", "Account", "Amount"])]
        out += bills.reversed().map { CSV.row([Day.string($0.date), $0.payee, $0.group, $0.account, "\(Cents.decimal($0.cents))"]) }
        if !conflicts.isEmpty {
            out += ["", CSV.row(["Tagged but counted elsewhere", "", "", "", ""])]
            out += conflicts.reversed().map { CSV.row([Day.string($0.date), $0.payee, $0.group, $0.account, "\(Cents.decimal($0.cents))"]) }
        }
        return out.joined(separator: "\n") + "\n"
    }
}

extension HomeOfficeWorksheet {
    /// The year `range` covers exactly. The limit depends on the whole year's profit, so nothing
    /// shorter or longer gets a worksheet.
    static func fullYear(_ range: ClosedRange<Date>) -> Int? {
        let y = Day.year(of: range.lowerBound)
        return range == Day.date(year: y, month: 1, day: 1)...Day.date(year: y, month: 12, day: 31) ? y : nil
    }

    /// The home's bills: whatever has the chosen tag, plus anything this business has on line 30.
    @MainActor
    static func collect(_ setup: HomeOfficeYear, business: Business, entries: [Entry], purchases: [Purchase],
                        range: ClosedRange<Date>, linked: [UUID: Entry], replaced: Set<UUID>) -> (bills: [Bill], conflicts: [Bill]) {
        var bills: [Bill] = [], conflicts: [Bill] = []
        for e in entries where !e.isVoid && !e.isSplit && !e.isTransfer {
            let root = e.splitParent ?? e
            // An itemized purchase stands in for its charge, as on the rest of Schedule C.
            if replaced.contains(root.uuid) { continue }
            let tags = e.tags.isEmpty ? root.tags : e.tags
            let owner = e.effectiveBusiness
            let onLine30 = owner?.uuid == business.uuid && e.vehicle == nil && e.effectiveTaxLine == .homeOffice
            guard onLine30 || setup.tagUUID.map(tags.contains) == true else { continue }
            let payee = root.payee?.name ?? ""
            let bill = Bill(id: e.persistentModelID, date: e.date, payee: payee,
                            group: e.category?.fullName.nilIfBlank ?? payee.nilIfBlank ?? "No category",
                            account: root.account?.name ?? "", cents: -e.amountCents, isPurchaseItem: false)
            if onLine30 || owner == nil { bills.append(bill) } else { conflicts.append(bill) }
        }
        for p in purchases {
            let charge = p.entryUUID.flatMap { linked[$0] }
            if charge?.isVoid == true { continue }
            let date = charge?.date ?? p.chargeDate
            guard range.contains(date) else { continue }
            for item in p.items ?? [] where !item.isHidden && !item.returned {
                let onLine30 = item.businessUUID == business.uuid && item.taxLine == .homeOffice
                guard onLine30 || setup.tagUUID.map(item.tags.contains) == true else { continue }
                // Unreviewed items are still counted through their charge.
                if let id = p.entryUUID, linked[id] != nil, !replaced.contains(id) { continue }
                let bill = Bill(id: item.persistentModelID, date: date, payee: p.vendor, group: item.shortName,
                                account: charge?.account?.name ?? "Unlinked purchase", cents: item.amountCents, isPurchaseItem: true)
                if onLine30 || item.businessUUID == nil { bills.append(bill) } else { conflicts.append(bill) }
            }
        }
        return (bills, conflicts)
    }
}
