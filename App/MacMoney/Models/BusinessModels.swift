import Foundation
import SwiftData

// Business bookkeeping for Schedule C (Profit or Loss From Business, sole proprietorship).
// Everything here is app-owned: a Money re-import never touches it.

/// Schedule C lines a transaction can roll up to.
enum TaxLine: String, CaseIterable, Codable, Identifiable {
    // Part I — Income
    case grossReceipts = "1"
    case returnsAllowances = "2"
    case otherIncome = "6"
    // Part III — Cost of goods sold
    case cogsPurchases = "36"
    case cogsLabor = "37"
    case cogsMaterials = "38"
    case cogsOther = "39"
    // Part II — Expenses
    case advertising = "8"
    case carTruck = "9"
    case commissions = "10"
    case contractLabor = "11"
    case depletion = "12"
    case depreciation = "13"
    case employeeBenefits = "14"
    case insurance = "15"
    case mortgageInterest = "16a"
    case otherInterest = "16b"
    case legalProfessional = "17"
    case office = "18"
    case pension = "19"
    case rentVehicles = "20a"
    case rentProperty = "20b"
    case repairs = "21"
    case supplies = "22"
    case taxesLicenses = "23"
    case travel = "24a"
    case meals = "24b"
    case utilities = "25"
    case wages = "26"
    case otherExpenses = "27a"
    case homeOffice = "30"
    // Not deducted on a line, but tracked for the accountant.
    case capitalPurchase = "asset"
    case notDeductible = "none"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grossReceipts: "Gross receipts or sales"
        case .returnsAllowances: "Returns and allowances"
        case .otherIncome: "Other income"
        case .cogsPurchases: "Purchases (COGS)"
        case .cogsLabor: "Cost of labor (COGS)"
        case .cogsMaterials: "Materials and supplies (COGS)"
        case .cogsOther: "Other costs (COGS)"
        case .advertising: "Advertising"
        case .carTruck: "Car and truck expenses"
        case .commissions: "Commissions and fees"
        case .contractLabor: "Contract labor"
        case .depletion: "Depletion"
        case .depreciation: "Depreciation and section 179"
        case .employeeBenefits: "Employee benefit programs"
        case .insurance: "Insurance (other than health)"
        case .mortgageInterest: "Interest: mortgage"
        case .otherInterest: "Interest: other"
        case .legalProfessional: "Legal and professional services"
        case .office: "Office expense"
        case .pension: "Pension and profit-sharing plans"
        case .rentVehicles: "Rent or lease: vehicles, machinery, equipment"
        case .rentProperty: "Rent or lease: other business property"
        case .repairs: "Repairs and maintenance"
        case .supplies: "Supplies"
        case .taxesLicenses: "Taxes and licenses"
        case .travel: "Travel"
        case .meals: "Deductible meals"
        case .utilities: "Utilities"
        case .wages: "Wages"
        case .otherExpenses: "Other expenses (Part V)"
        case .homeOffice: "Business use of home"
        case .capitalPurchase: "Equipment / asset purchase (for depreciation)"
        case .notDeductible: "Business, not deductible"
        }
    }

    var label: String {
        switch self {
        case .capitalPurchase, .notDeductible: title
        default: "Line \(rawValue) · \(title)"
        }
    }

    enum Part: String { case income = "Part I · Income", cogs = "Part III · Cost of Goods Sold", expenses = "Part II · Expenses", other = "Tracked, not deducted" }

    var part: Part {
        switch self {
        case .grossReceipts, .returnsAllowances, .otherIncome: .income
        case .cogsPurchases, .cogsLabor, .cogsMaterials, .cogsOther: .cogs
        case .capitalPurchase, .notDeductible: .other
        default: .expenses
        }
    }

    /// Share of the amount that is deductible (meals are 50%).
    var deductiblePercent: Int { self == .meals ? 50 : 100 }
}

enum VehicleExpense: String, CaseIterable, Codable, Identifiable {
    case fuel, repairs, tires, insurance, registration, parkingTolls, loanInterest, lease, washing, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fuel: "Gas & fuel"
        case .repairs: "Oil, repairs & maintenance"
        case .tires: "Tires"
        case .insurance: "Insurance"
        case .registration: "Registration & license"
        case .parkingTolls: "Parking & tolls"
        case .loanInterest: "Loan interest"
        case .lease: "Lease payments"
        case .washing: "Washing"
        case .other: "Other"
        }
    }

    /// What belongs in this type, shown where it's chosen.
    var hint: String {
        switch self {
        case .fuel: "Gas, diesel or charging for this vehicle only. If a receipt includes snacks or another vehicle, split it first."
        case .repairs: "Oil changes, repairs, parts and maintenance. Keep the receipts."
        case .tires: "Tires, mounting and balancing. Keep the receipts."
        case .insurance: "This vehicle's share of the premium. If the bill covers several vehicles, split it first."
        case .registration: "Registration, tags, title and inspection fees."
        case .parkingTolls: "Parking and tolls on business trips. Counted in full with either deduction method. Parking at your regular workplace is commuting."
        case .loanInterest: "Only the interest part of a loan payment, so split it from the principal. Your accountant may put it on another line."
        case .lease: "Lease payments. They go on line 20a, not line 9. Not for loan payments."
        case .washing: "Car washes and detailing."
        case .other: "Other running costs, such as roadside assistance. Not the vehicle's price or loan principal: depreciation covers those."
        }
    }
}

enum MileageKind: String, CaseIterable, Codable, Identifiable {
    case business, commuting, personal
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    static let hint = """
        Business: between work locations, or to clients, suppliers and events.
        Commuting: between home and your regular workplace. Never deductible.
        Personal: everything else.
        Whether drives from home are business can depend on your home office. Ask your accountant.
        """
}

@Model
final class Business {
    var uuid: UUID = UUID()
    var name: String = ""
    var ein: String?
    var notes: String?
    /// Inactive businesses stay out of assignment pickers while keeping historical reports.
    /// Stored inverted (`isArchived = false`) so older backups without this column migrate as active.
    var isArchived: Bool = false
    /// Business use of the home by tax year (`HomeOfficeYear`), as JSON.
    var homeOfficeJSON: String = ""

    @Relationship(deleteRule: .nullify, inverse: \Account.business)
    var accounts: [Account]? = []
    @Relationship(deleteRule: .nullify, inverse: \Entry.business)
    var entries: [Entry]? = []
    @Relationship(deleteRule: .nullify, inverse: \Vehicle.business)
    var vehicles: [Vehicle]? = []

    init(name: String) { self.name = name }

    var isActive: Bool {
        get { !isArchived }
        set { isArchived = !newValue }
    }
}

extension Array where Element == Business {
    var active: [Business] { filter(\.isActive) }
    var archived: [Business] { filter(\.isArchived) }
}

@MainActor
enum BusinessStore {
    /// Deletes a business and clears any UUID references on purchase items, assets, and settings.
    static func delete(_ business: Business, in context: ModelContext) {
        let id = business.uuid
        let items = (try? context.fetch(FetchDescriptor<PurchaseItem>(predicate: #Predicate { $0.businessUUID == id }))) ?? []
        for item in items { item.businessUUID = nil }
        let assets = (try? context.fetch(FetchDescriptor<Asset>(predicate: #Predicate { $0.businessUUID == id }))) ?? []
        for asset in assets { asset.businessUUID = nil }
        let settings = (try? context.fetch(FetchDescriptor<AppSettings>())) ?? []
        for s in settings where s.purchasesBusinessUUID == id { s.purchasesBusinessUUID = nil }
        context.delete(business)
        try? context.save()
    }
}

@Model
final class Vehicle {
    var uuid: UUID = UUID()
    var name: String = ""
    var business: Business?
    var placedInService: Date?
    /// "standard" (IRS mileage rate) or "actual" (expenses × business-use %).
    var methodRaw: String = "standard"
    var isActive: Bool = true
    /// Total miles driven per year from the odometer ("2026": 14250). Falls back to the log total.
    var yearTotalsJSON: String = ""

    @Relationship(deleteRule: .cascade, inverse: \MileageEntry.vehicle)
    var trips: [MileageEntry]? = []
    @Relationship(deleteRule: .nullify, inverse: \Entry.vehicle)
    var entries: [Entry]? = []

    init(name: String) { self.name = name }

    var usesStandardRate: Bool {
        get { methodRaw == "standard" }
        set { methodRaw = newValue ? "standard" : "actual" }
    }

    /// Whether it was in service on `date`, so a cost then can be its own.
    func wasInService(on date: Date) -> Bool { placedInService.map { date >= $0 } ?? true }

    /// Costs assigned to it in `range`, by type. Split transactions count by their lines.
    func costs(in range: ClosedRange<Date>) -> [VehicleExpense: Int] {
        (entries ?? []).filter { !$0.isVoid && !$0.isSplit && range.contains($0.date) }
            .reduce(into: [:]) { $0[$1.vehicleExpense ?? .other, default: 0] -= $1.amountCents }
    }

    /// Something about the year's miles and costs that would leave the deduction wrong, if anything.
    static func reminder(usesStandardRate: Bool, businessTenths: Int, costs: [VehicleExpense: Int]) -> String? {
        let running = costs.filter { $0.key != .parkingTolls }.values.reduce(0, +)
        if usesStandardRate {
            return running == 0 ? nil : "With the standard mileage rate, only parking and tolls are added. The other costs assigned here aren't deducted."
        }
        if businessTenths > 0 && running == 0 {
            return "No running costs are assigned yet. With actual expenses, miles only set the business-use share, so assign the fuel, insurance and repairs too."
        }
        if businessTenths == 0 && running > 0 {
            return "No business miles are logged, so none of these costs are deducted. Log or import the miles."
        }
        return nil
    }

    /// Deletes the vehicle and its trips. Transactions assigned to it stay with its business, which
    /// they may have had only through the vehicle, and need a Schedule C line of their own.
    @MainActor
    func delete(from context: ModelContext) throws {
        for e in entries ?? [] {
            if e.business == nil && !e.isPersonal { e.business = business }
            e.vehicle = nil
            e.vehicleExpense = nil
        }
        // Rules for it stop, rather than send new costs to the business with nowhere to go.
        for rule in (try? context.fetch(FetchDescriptor<PayeeRule>())) ?? [] where rule.vehicleUUID == uuid {
            rule.vehicleUUID = nil
            rule.vehicleExpense = nil
            rule.isEnabled = false
        }
        context.delete(self)
        try context.save()
    }

    var yearTotals: [String: Int] {
        get { (try? JSONDecoder().decode([String: Int].self, from: Data(yearTotalsJSON.utf8))) ?? [:] }
        set { yearTotalsJSON = String(decoding: (try? JSONEncoder().encode(newValue)) ?? Data(), as: UTF8.self) }
    }
}

@Model
final class MileageEntry {
    var uuid: UUID = UUID()
    var vehicle: Vehicle?
    var date: Date = Date()
    /// Miles in tenths (123.4 mi = 1234), exact like cents.
    var tenthMiles: Int = 0
    var kindRaw: String = MileageKind.business.rawValue
    var purpose: String = ""
    /// Where the drive began and ended, when it was imported.
    var startPlace: String = ""
    var endPlace: String = ""
    /// Identifies an imported drive ("mileiq:…") so importing again updates it. Empty if typed in.
    var sourceKey: String = ""

    init(date: Date, tenthMiles: Int, kind: MileageKind, purpose: String) {
        self.date = date
        self.tenthMiles = tenthMiles
        self.kindRaw = kind.rawValue
        self.purpose = purpose
    }

    var kind: MileageKind { MileageKind(rawValue: kindRaw) ?? .business }
}

/// IRS standard mileage rates for business, in cents per mile (irs.gov/tax-professionals/standard-mileage-rates).
/// Editable in the app for new years; edits are kept in `AppSettings`.
struct MileageRates {
    static let builtIn: [Int: Double] = [
        2015: 57.5, 2016: 54, 2017: 53.5, 2018: 54.5, 2019: 58, 2020: 57.5,
        2021: 56, 2022: 58.5, 2023: 65.5, 2024: 67, 2025: 70, 2026: 72.5,
    ]
    /// The rate from July 1, in years the IRS changed it midway.
    static let builtInLate: [Int: Double] = [2022: 62.5, 2026: 76]

    let rates: [Int: Double]
    let late: [Int: Double]

    init(_ settings: AppSettings) {
        let edited = settings.mileageRates
        rates = Self.all(settings)
        // A different rate entered for the year (a blended one, say) covers the whole year.
        late = Self.builtInLate.filter { edited[$0.key] == nil || edited[$0.key] == Self.builtIn[$0.key] }
            .merging(settings.lateMileageRates) { _, new in new }
    }

    func cents(on date: Date) -> Double? {
        let year = Day.year(of: date)
        if Day.calendar.component(.month, from: date) >= 7, let rate = late[year] { return rate }
        return rates[year]
    }

    /// What a drive is worth at the standard rate, in cents.
    func value(tenthMiles: Int, on date: Date) -> Int? {
        cents(on: date).map { Int((Double(tenthMiles) / 10 * $0).rounded()) }
    }

    static func all(_ settings: AppSettings) -> [Int: Double] {
        builtIn.merging(settings.mileageRates) { _, new in new }
    }
}
