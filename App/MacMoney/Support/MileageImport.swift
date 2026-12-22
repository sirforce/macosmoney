import Foundation
import SwiftData

/// Reads the drives in a MileIQ report saved as CSV. Drives are matched by their start and end
/// time, so importing a corrected report updates them instead of adding them twice.
/// See docs/importing-mileage.md.
struct MileageImport {
    struct Row: Identifiable, Equatable {
        /// Line in the file, for messages.
        let id: Int
        var key: String
        var date: Date
        var kind: MileageKind
        var tenthMiles: Int
        var startPlace: String
        var endPlace: String
        var purpose: String
        /// The vehicle's name in MileIQ; empty if none was set.
        var vehicle: String
        /// The rate MileIQ used, in cents per mile.
        var rateCents: Double?
    }

    enum Target: Hashable {
        case existing(PersistentIdentifier), new, skip
    }

    struct Result: Equatable {
        var added = 0, updated = 0, unchanged = 0, removed = 0
    }

    static let keyPrefix = "mileiq:"

    var rows: [Row] = []
    /// Drives not yet classified in MileIQ, which are left out.
    var unclassified = 0
    /// Parking and tolls typed into MileIQ. Shown, not imported: the charges are in the register.
    var parkingTollsCents = 0
    /// Days the report covers, unclassified drives included.
    var days: ClosedRange<Date>?
    /// Anything that couldn't be read. Nothing is imported while there are any.
    var problems: [String] = []
    /// The closing Totals line was found, so the file wasn't cut short.
    var isComplete = false

    /// Vehicle names in the order they first appear.
    var vehicles: [String] {
        var seen = Set<String>()
        return rows.map(\.vehicle).filter { seen.insert($0).inserted }
    }

    /// Business drives with no reason given. The IRS expects one for each.
    var withoutPurpose: Int { rows.filter { $0.kind == .business && $0.purpose.isEmpty }.count }

    static func miles(_ tenths: Int) -> String { (Double(tenths) / 10).formatted(.number.precision(.fractionLength(1))) }

    // MARK: Reading

    init(csv text: String) {
        let lines = CSV.parse(text)
        func name(_ s: String) -> String { s.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces).uppercased() }
        // A summary with spreadsheet formulas comes first; the drives start under this heading.
        guard let top = lines.firstIndex(where: { $0.contains { name($0) == "START_DATE" } }) else {
            problems = ["This isn't a MileIQ report MacMoney can read. In MileIQ, download the report as CSV."]
            return
        }
        let header = lines[top].map(name)
        func column(_ n: String) -> Int? { header.firstIndex(of: n) }
        guard let startCol = column("START_DATE"), let categoryCol = column("CATEGORY"), let milesCol = column("MILES") else {
            problems = [header.contains { $0.hasPrefix("KILOMET") || $0 == "KM" }
                ? "This report is in kilometers. Switch MileIQ to miles and download it again."
                : "The report needs the columns START_DATE, CATEGORY and MILES."]
            return
        }

        var used: [String: Int] = [:]
        for (i, cells) in lines.enumerated().dropFirst(top + 1) {
            func cell(_ col: Int?) -> String {
                guard let col, col < cells.count else { return "" }
                return cells[col].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if cells.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            if cell(0).lowercased() == "totals" { isComplete = true; break }
            func fail(_ message: String) { problems.append("Row \(i + 1): \(message)") }

            let start = cell(startCol)
            guard let date = AssetImport.date(String(start.prefix { $0 != " " })) else { fail("“\(start)” isn't a date."); continue }
            days = min(days?.lowerBound ?? date, date)...max(days?.upperBound ?? date, date)

            let purpose = cell(column("PURPOSE")), category = cell(categoryCol).lowercased()
            var kind: MileageKind
            switch category {
            case "business": kind = .business
            case "personal": kind = .personal
            case "commute", "commuting": kind = .commuting
            case "", "unclassified": unclassified += 1; continue
            default: fail("the category “\(cell(categoryCol))” isn't Business or Personal."); continue
            }
            // MileIQ files commuting as a purpose. It's never deductible, whatever the category says.
            if ["commute", "commuting"].contains(purpose.lowercased()) { kind = .commuting }

            guard let miles = Double(cell(milesCol).replacingOccurrences(of: ",", with: "")), miles >= 0, miles < 100_000 else {
                fail("“\(cell(milesCol))” isn't a number of miles."); continue
            }
            // "Business" as the purpose of a business drive says nothing; leave it blank.
            let reason = purpose.lowercased() == category ? "" : purpose
            let notes = cell(column("NOTES"))
            let base = "\(Self.keyPrefix)\(start)|\(cell(column("END_DATE")))"
            used[base, default: 0] += 1
            rows.append(Row(id: i + 1, key: used[base] == 1 ? base : "\(base)#\(used[base]!)", date: date, kind: kind,
                            tenthMiles: Int((miles * 10).rounded()), startPlace: cell(column("START")), endPlace: cell(column("STOP")),
                            purpose: [reason, notes].filter { !$0.isEmpty }.joined(separator: ": "), vehicle: cell(column("VEHICLE")),
                            rateCents: Double(cell(column("RATE"))).map { $0 * 100 }))
            for col in ["PARKING", "TOLLS"] { parkingTollsCents += Cents.parse(cell(column(col))) ?? 0 }
        }
        if rows.isEmpty && problems.isEmpty {
            problems.append(unclassified > 0 ? "None of the \(unclassified) drives are classified yet. Classify them in MileIQ, then download the report again."
                                             : "There are no drives in the report.")
        }
    }

    // MARK: Matching

    /// The vehicle each name most likely means: the same name, one name containing the other, or a new one.
    @MainActor
    func suggestedTargets(in vehicles: [Vehicle]) -> [String: Target] {
        var targets: [String: Target] = [:]
        for name in self.vehicles {
            let n = name.lowercased()
            let exact = vehicles.filter { $0.name.trimmingCharacters(in: .whitespaces).lowercased() == n }
            let close = vehicles.filter { v in
                let have = v.name.trimmingCharacters(in: .whitespaces).lowercased()
                return !n.isEmpty && !have.isEmpty && (have.contains(n) || n.contains(have))
            }
            if let v = exact.first ?? (close.count == 1 ? close[0] : nil) {
                targets[name] = .existing(v.persistentModelID)
            } else {
                targets[name] = n.isEmpty ? .skip : .new
            }
        }
        return targets
    }

    /// Drives already imported into this business, by key.
    @MainActor
    static func imported(in business: Business) -> [String: MileageEntry] {
        let trips = (business.vehicles ?? []).flatMap { $0.trips ?? [] }.filter { $0.sourceKey.hasPrefix(keyPrefix) }
        return Dictionary(trips.map { ($0.sourceKey, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Drives imported before, on days this report covers, that it no longer lists as classified:
    /// deleted, joined to another drive, or unclassified in MileIQ since.
    @MainActor
    func missing(from imported: [String: MileageEntry]) -> [MileageEntry] {
        guard let days else { return [] }
        let keys = Set(rows.map(\.key))
        return imported.values.filter { days.contains($0.date) && !keys.contains($0.sourceKey) }
    }

    /// Whether an imported drive already says what the report says.
    @MainActor
    static func isSame(_ t: MileageEntry, _ r: Row, vehicle: Vehicle?) -> Bool {
        t.date == r.date && t.tenthMiles == r.tenthMiles && t.kind == r.kind && t.startPlace == r.startPlace && t.endPlace == r.endPlace
            && (r.purpose.isEmpty || t.purpose == r.purpose) && t.vehicle?.persistentModelID == vehicle?.persistentModelID
    }

    // MARK: Applying

    @MainActor
    @discardableResult
    func apply(to business: Business, targets: [String: Target], removeMissing: Bool, in context: ModelContext) throws -> Result {
        guard problems.isEmpty else { return Result() }
        var result = Result()
        let imported = Self.imported(in: business)
        if removeMissing {
            for t in missing(from: imported) { context.delete(t); result.removed += 1 }
        }
        var destinations: [String: Vehicle] = [:]
        for name in vehicles {
            switch targets[name] ?? .skip {
            case .existing(let id): destinations[name] = business.vehicles?.first { $0.persistentModelID == id }
            case .new:
                let v = Vehicle(name: name.isEmpty ? "Vehicle" : name)
                context.insert(v)
                v.business = business
                destinations[name] = v
            case .skip: break
            }
        }
        for r in rows {
            guard let vehicle = destinations[r.vehicle] else { continue }
            let trip: MileageEntry
            if let t = imported[r.key] {
                if Self.isSame(t, r, vehicle: vehicle) { result.unchanged += 1; continue }
                trip = t
                result.updated += 1
            } else {
                trip = MileageEntry(date: r.date, tenthMiles: r.tenthMiles, kind: r.kind, purpose: r.purpose)
                trip.sourceKey = r.key
                context.insert(trip)
                result.added += 1
            }
            trip.date = r.date
            trip.tenthMiles = r.tenthMiles
            trip.kindRaw = r.kind.rawValue
            if !r.purpose.isEmpty { trip.purpose = r.purpose }
            trip.startPlace = r.startPlace
            trip.endPlace = r.endPlace
            if trip.vehicle?.persistentModelID != vehicle.persistentModelID { trip.vehicle = vehicle }
        }
        try context.save()
        return result
    }
}
