import Foundation
import SwiftData

/// Reads a business's asset list from a CSV made from its depreciation schedule: one row per asset,
/// one column per tax year. Meant for bringing in existing history once; importing the same file
/// again updates the same assets instead of adding them twice. See docs/importing-assets.md.
struct AssetImport {
    struct Row: Identifiable, Equatable {
        /// Line in the file, for messages.
        let id: Int
        var name: String
        var placedInService: Date
        var costCents: Int
        var method = ""
        /// All depreciation before the first year column, Section 179 and bonus included.
        var priorCents = 0
        var years: [Int: Int] = [:]
        var notes = ""

        var remainingCents: Int { costCents - priorCents - years.values.reduce(0, +) }
    }

    var rows: [Row] = []
    /// Tax years with a column, and the ones headed as estimates ("2026 est").
    var years: [Int] = []
    var estimatedYears: Set<Int> = []
    /// Anything that couldn't be read. Nothing is imported while there are any.
    var problems: [String] = []

    func total(_ year: Int) -> Int { rows.reduce(0) { $0 + ($1.years[year] ?? 0) } }

    static let template = """
    Asset,Placed in Service,Cost,Method,Prior Depreciation,2025,2026 est,Notes
    Example camera,2023-04-15,3000.00,5-yr MACRS 200DB HY,1560.00,576.00,345.60,Replace these rows with your own
    Example printer (Section 179),2024-08-22,900.00,Section 179,900.00,0,0,Prior Depreciation includes Section 179 and bonus

    """

    // MARK: Reading

    init(csv text: String) {
        let lines = CSV.parse(text)
        guard let header = lines.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }) else {
            problems = ["The file is empty."]
            return
        }
        func column(_ names: String...) -> Int? { header.firstIndex { names.contains($0) } }
        let nameCol = column("asset", "description", "asset description")
        let dateCol = column("placed in service", "date in service", "in service")
        let costCol = column("cost", "cost or basis", "cost / basis")
        let methodCol = column("method")
        let priorCol = column("prior depreciation", "prior")
        let notesCol = column("notes")
        var known = Set([nameCol, dateCol, costCol, methodCol, priorCol, notesCol].compactMap { $0 })

        var yearCols: [(col: Int, year: Int)] = []
        for (i, h) in header.enumerated() where h.range(of: #"^(19|20)\d\d( est(imated?)?\.?)?$"#, options: .regularExpression) != nil {
            let year = Int(h.prefix(4))!
            if yearCols.contains(where: { $0.year == year }) { problems.append("There are two columns for \(year).") }
            yearCols.append((i, year))
            known.insert(i)
            if h.count > 4 { estimatedYears.insert(year) }
        }
        years = yearCols.map(\.year).sorted()
        for (i, h) in header.enumerated() where !known.contains(i) && !h.isEmpty {
            problems.append("Column “\(lines[0][i])” isn't one MacMoney knows.")
        }
        guard let nameCol, let dateCol, let costCol else {
            problems.append("The first row needs the columns Asset, Placed in Service and Cost.")
            return
        }

        for (i, cells) in lines.enumerated().dropFirst() {
            func cell(_ col: Int?) -> String {
                guard let col, col < cells.count else { return "" }
                return cells[col].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if cells.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            let name = cell(nameCol)
            let label = name.isEmpty ? "Row \(i + 1)" : "Row \(i + 1) (\(name))"
            var ok = true
            func fail(_ message: String) { problems.append("\(label): \(message)"); ok = false }
            func money(_ col: Int?, _ what: String) -> Int {
                let s = cell(col)
                if s.isEmpty { return 0 }
                guard let cents = Cents.parse(s), cents >= 0 else { fail("\(what) “\(s)” isn't an amount."); return 0 }
                return cents
            }

            if cells.count > header.count { fail("it has more cells than the heading row. Put quotes around amounts with commas.") }
            if name.isEmpty { fail("the asset name is missing.") }
            let date = Self.date(cell(dateCol))
            if date == nil { fail("“\(cell(dateCol))” isn't a date. Use 2024-08-22 or 8/22/2024.") }
            if cell(costCol).isEmpty { fail("the cost is missing.") }
            var row = Row(id: i + 1, name: name, placedInService: date ?? Day.today, costCents: money(costCol, "cost"))
            row.method = cell(methodCol)
            row.priorCents = money(priorCol, "prior depreciation")
            row.notes = cell(notesCol)
            for (col, year) in yearCols {
                let cents = money(col, "\(year)")
                if cents != 0 { row.years[year] = cents }
            }
            if ok { rows.append(row) }
        }
        if rows.isEmpty && problems.isEmpty { problems.append("There are no assets in the file.") }
    }

    /// "2024-08-22", "8/22/2024" or "8/22/24", rejecting days that don't exist.
    static func date(_ s: String) -> Date? {
        let iso = s.split(separator: "-").compactMap { Int($0) }, us = s.split(separator: "/").compactMap { Int($0) }
        var ymd: (Int, Int, Int)
        if iso.count == 3 { ymd = (iso[0], iso[1], iso[2]) } else if us.count == 3 { ymd = (us[2], us[0], us[1]) } else { return nil }
        if us.count == 3, ymd.0 < 100 { ymd.0 += ymd.0 < 70 ? 2000 : 1900 }
        guard (1900...2100).contains(ymd.0), (1...12).contains(ymd.1), (1...31).contains(ymd.2) else { return nil }
        let day = Day.date(year: ymd.0, month: ymd.1, day: ymd.2)
        return Day.calendar.component(.day, from: day) == ymd.2 ? day : nil
    }

    // MARK: Applying

    /// Pairs each row with the asset it matches (same name, date and cost), or nil for a new one.
    /// Each asset is used once, so two identical items stay two.
    @MainActor
    func matches(in assets: [Asset]) -> [Int: Asset] {
        var free = assets
        var found: [Int: Asset] = [:]
        for row in rows {
            guard let i = free.firstIndex(where: {
                $0.name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(row.name) == .orderedSame
                    && $0.placedInService == row.placedInService && $0.costCents == row.costCents
            }) else { continue }
            found[row.id] = free.remove(at: i)
        }
        return found
    }

    @MainActor
    @discardableResult
    func apply(to business: Business, in context: ModelContext) throws -> (added: Int, updated: Int) {
        guard problems.isEmpty else { return (0, 0) }
        let matched = matches(in: Asset.all(for: business, in: context))
        for row in rows {
            let asset: Asset
            if let existing = matched[row.id] {
                asset = existing
            } else {
                asset = Asset(name: row.name)
                asset.businessUUID = business.uuid
                asset.placedInService = row.placedInService
                asset.costCents = row.costCents
                context.insert(asset)
            }
            if !row.method.isEmpty { asset.method = row.method }
            if asset.notes.isEmpty { asset.notes = row.notes }
            // Years already listed from before this file's first column are part of its prior figure,
            // so taking both would count them twice: keep the more detailed history.
            let first = years.first ?? Int.max
            if !asset.yearAmounts.keys.contains(where: { $0 < first }) { asset.priorDepreciationCents = row.priorCents }
            var amounts = asset.yearAmounts
            for year in years { amounts[year] = row.years[year] }
            asset.yearAmounts = amounts
            asset.estimatedYears = asset.estimatedYears.subtracting(years).union(estimatedYears.intersection(row.years.keys))
        }
        try context.save()
        return (rows.count - matched.count, matched.count)
    }
}
