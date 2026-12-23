import SwiftUI
import SwiftData
import Charts

// MARK: - Profit & Loss

/// Income and expenses by category for one business, with a monthly net chart.
struct ProfitLossView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    let business: Business

    @State private var year = Day.year(of: Day.today) - (DemoTour.preset("business.lastYear") == nil ? 0 : 1)
    @State private var custom = false
    @State private var from = Day.startOfYear(Day.today)
    @State private var to = Day.today
    @State private var tagFilter = TagFilter()
    @State private var data: PL?

    struct PL {
        var income: [(name: String, cents: Int)] = []
        var expense: [(name: String, cents: Int)] = []
        var months: [(month: Date, income: Int, expense: Int)] = []
        var totalIncome: Int { income.reduce(0) { $0 + $1.cents } }
        var totalExpense: Int { expense.reduce(0) { $0 + $1.cents } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                PeriodPicker(year: $year, custom: $custom, from: $from, to: $to)
                TagFilterButton(filter: $tagFilter)
                Spacer()
            }
            .padding(12)
            Divider()
            if let data {
                HStack(alignment: .top, spacing: 0) {
                    List {
                        Section("Income — \(Cents.string(data.totalIncome))") {
                            ForEach(data.income, id: \.name) { row($0.name, $0.cents) }
                        }
                        Section("Expenses — \(Cents.string(data.totalExpense))") {
                            ForEach(data.expense, id: \.name) { row($0.name, $0.cents) }
                        }
                        Section {
                            row("Net profit (loss)", data.totalIncome - data.totalExpense).bold()
                        }
                    }
                    .frame(minWidth: 380)
                    Chart {
                        ForEach(data.months, id: \.month) { m in
                            BarMark(x: .value("Month", m.month, unit: .month), y: .value("Income", Double(m.income) / 100))
                                .foregroundStyle(by: .value("Type", "Income"))
                                .position(by: .value("Type", "Income"))
                            BarMark(x: .value("Month", m.month, unit: .month), y: .value("Expenses", Double(m.expense) / 100))
                                .foregroundStyle(by: .value("Type", "Expenses"))
                                .position(by: .value("Type", "Expenses"))
                        }
                    }
                    .chartForegroundStyleScale(["Income": Color.green, "Expenses": Color.red])
                    .padding()
                    .frame(minWidth: 380)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: "\(business.uuid)|\(index.version)|\(year)|\(custom)|\(from)|\(to)|\(tagFilter.hashValue)") { data = build() }
    }

    private func row(_ name: String, _ cents: Int) -> some View {
        HStack { Text(name); Spacer(); Text(Cents.string(cents)).monospacedDigit().foregroundStyle(cents < 0 ? .red : .primary) }
    }

    private func build() -> PL {
        let range = PeriodPicker.range(year: year, custom: custom, from: from, to: to)
        let lower = range.lowerBound, upper = range.upperBound
        let entries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.date >= lower && $0.date <= upper }))) ?? []
        let purchases = (try? context.fetch(FetchDescriptor<Purchase>())) ?? []
        let bid = business.persistentModelID
        let buuid = business.uuid

        var entryByUUID: [UUID: Entry] = [:]
        for e in entries where !e.isSplitLine { entryByUUID[e.uuid] = e }
        let missingLinkedUUIDs = Set(purchases.compactMap(\.entryUUID)).subtracting(entryByUUID.keys)
        for uuid in missingLinkedUUIDs {
            if let e = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.uuid == uuid })))?.first {
                entryByUUID[uuid] = e
            }
        }
        let replacedEntryUUIDs = Set(purchases.compactMap { $0.hasReviewedItems ? $0.entryUUID : nil })

        // The home office worksheet replaces anything put on line 30 directly.
        let homeYear = tagFilter.isActive ? nil : HomeOfficeWorksheet.fullYear(range).flatMap { business.homeOffice($0).method == .undecided ? nil : $0 }
        var income: [String: Int] = [:], expense: [String: Int] = [:]
        var months: [Date: (Int, Int)] = [:]
        for e in entries {
            guard !e.isVoid, !e.isSplit, !e.isTransfer, e.effectiveBusiness?.persistentModelID == bid else { continue }
            let root = e.splitParent ?? e
            if replacedEntryUUIDs.contains(root.uuid) { continue }
            if homeYear != nil, e.vehicle == nil, e.effectiveTaxLine == .homeOffice { continue }
            let effectiveTags = e.tags.isEmpty && e.splitParent != nil ? root.tags : e.tags
            guard tagFilter.matches(effectiveTags) else { continue }
            let portion = Int((Double(e.amountCents) * Double(e.businessPercent) / 100).rounded())
            let name = e.vehicle.map { "Vehicle: \($0.name)" } ?? e.category?.fullName ?? "(no category)"
            let m = Day.startOfMonth(e.date)
            if portion >= 0 && e.category?.kind != .expense {
                income[name, default: 0] += portion
                months[m, default: (0, 0)].0 += portion
            } else {
                expense[name, default: 0] += -portion
                months[m, default: (0, 0)].1 += -portion
            }
        }
        // Itemized PurchaseItems (using linked charge date when linked, else purchase.chargeDate).
        for p in purchases {
            let linked = p.entryUUID.flatMap { entryByUUID[$0] }
            if let linked, linked.isVoid { continue }
            let effectiveDate = linked?.date ?? p.chargeDate
            guard range.contains(effectiveDate) else { continue }
            let m = Day.startOfMonth(effectiveDate)
            for item in p.sortedItems {
                guard !item.isHidden, !item.returned, item.businessUUID == buuid else { continue }
                guard item.taxLine != .capitalPurchase && item.taxLine != .notDeductible else { continue }
                if homeYear != nil, item.taxLine == .homeOffice { continue }
                guard tagFilter.matches(item.tags) else { continue }
                let pct = max(0, min(100, item.businessPercent))
                let portion = Int((Double(item.amountCents) * Double(pct) / 100).rounded())
                let name = item.taxLine?.title ?? (item.department.isEmpty ? "Itemized Purchases" : item.department)
                expense[name, default: 0] += portion
                months[m, default: (0, 0)].1 += portion
            }
        }
        // Depreciation isn't a transaction; it comes from the asset list (omitted when filtering by tags).
        if !tagFilter.isActive {
            let depreciation = Asset.all(for: business, in: context).reduce(0) { $0 + $1.depreciationCents(in: range) }
            if depreciation != 0 { expense["Depreciation (asset list)"] = depreciation }
            // Nor is the home office, once a method is chosen for a full tax year.
            if homeYear != nil,
               let home = ScheduleCReport(business: business, range: range, context: context).homeOffice, home.line30Cents != 0 {
                expense["Home office (line 30)"] = home.line30Cents
            }
        }
        var pl = PL()
        pl.income = income.map { ($0.key, $0.value) }.sorted { $0.cents > $1.cents }
        pl.expense = expense.map { ($0.key, $0.value) }.sorted { $0.cents > $1.cents }
        pl.months = months.map { ($0.key, $0.value.0, $0.value.1) }.sorted { $0.month < $1.month }
        return pl
    }
}

// MARK: - Tax line setup

/// Map categories to Schedule C lines once; every business transaction in that category follows.
struct TaxLineSetupView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Query private var categories: [Category]
    let business: Business

    @State private var search = ""
    @State private var onlyUsed = true
    @State private var sortOrder = [KeyPathComparator(\CategoryLineRow.usage, order: .reverse)]

    struct CategoryLineRow: Identifiable {
        let category: Category
        let name: String
        let kind: String
        let line: String
        let usage: Int
        var id: PersistentIdentifier { category.persistentModelID }
    }

    var body: some View {
        let used = Dictionary(grouping: index.rows.filter { $0.business == business.name }, by: \.category).mapValues(\.count)
        let q = search.lowercased()
        let rows = categories.filter { !$0.isRoot }
            .map { CategoryLineRow(category: $0, name: $0.fullName, kind: $0.kind.rawValue.capitalized,
                                   line: $0.scheduleCLine ?? "", usage: used[$0.fullName] ?? 0) }
            .filter { (!onlyUsed || $0.usage > 0) && (q.isEmpty || $0.name.lowercased().contains(q)) }
            .sorted(using: sortOrder)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                TextField("Search categories", text: $search).textFieldStyle(.roundedBorder).frame(width: 260)
                Toggle("Only categories used by \(business.name)", isOn: $onlyUsed).toggleStyle(.checkbox)
                Spacer()
                Text("Lines apply to business transactions in every business; vehicle costs go through Vehicles.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()
            Table(rows, sortOrder: $sortOrder) {
                TableColumn("Category", value: \.name) { r in Text(r.name) }.width(min: 200, ideal: 300)
                TableColumn("Type", value: \.kind) { r in Text(r.kind).foregroundStyle(.secondary) }.width(70)
                TableColumn("Business uses", value: \.usage) { r in Text(r.usage == 0 ? "" : "\(r.usage)").monospacedDigit() }.width(90)
                TableColumn("Schedule C line", value: \.line) { r in
                    Menu(r.category.scheduleCLine.flatMap(TaxLine.init)?.label ?? "Not set") {
                        Button("Not set") { set(r.category, nil) }
                        Divider()
                        ForEach([TaxLine.Part.income, .expenses, .cogs, .other], id: \.self) { part in
                            Section(part.rawValue) {
                                ForEach(TaxLine.allCases.filter { $0.part == part }) { line in
                                    Button(line.label) { set(r.category, line) }
                                }
                            }
                        }
                    }
                    .foregroundStyle(r.line.isEmpty && r.usage > 0 ? .orange : .primary)
                }
                .width(min: 260, ideal: 340)
            }
        }
    }

    private func set(_ c: Category, _ line: TaxLine?) {
        c.scheduleCLine = line?.rawValue
        try? context.save()
    }
}

// MARK: - Vehicles & mileage

struct VehiclesView: View {
    @Environment(\.modelContext) private var context
    let business: Business
    var open: (PersistentIdentifier, PersistentIdentifier) -> Void = { _, _ in }
    @State private var selection: PersistentIdentifier?
    @State private var showRates = false
    @State private var picking = false
    @State private var plan: PlanBox?
    @State private var message: String?
    @State private var deleting: Vehicle?

    private struct PlanBox: Identifiable {
        let id = UUID()
        let plan: MileageImport
    }

    private var vehicles: [Vehicle] { (business.vehicles ?? []).sorted { $0.name < $1.name } }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(vehicles, selection: $selection) { v in
                    Label(v.isActive ? v.name : "\(v.name) (inactive)", systemImage: "car").foregroundStyle(v.isActive ? .primary : .secondary)
                }
                .contextMenu(forSelectionType: PersistentIdentifier.self) { ids in
                    if let v = vehicles.first(where: { ids.contains($0.persistentModelID) }) {
                        Button(v.isActive ? "Mark Inactive" : "Mark Active") { v.isActive.toggle(); try? context.save() }
                        Divider()
                        Button("Delete Vehicle…", role: .destructive) { deleting = v }
                    }
                }
                .onDeleteCommand { deleting = vehicles.first { $0.persistentModelID == selection } }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button { picking = true } label: { Label("Import from MileIQ…", systemImage: "square.and.arrow.down") }
                            .help("Bring in drives from a MileIQ report saved as CSV. Importing again updates the same drives.")
                        Spacer(minLength: 0)
                        Button { deleting = vehicles.first { $0.persistentModelID == selection } } label: { Label("Delete Vehicle", systemImage: "trash") }
                            .labelStyle(.iconOnly)
                            .disabled(!vehicles.contains { $0.persistentModelID == selection })
                            .help("Delete the selected vehicle and its trips")
                    }
                    HStack {
                        Button { addVehicle() } label: { Label("Add Vehicle", systemImage: "plus") }
                        Spacer()
                        Button("IRS Rates…") { showRates = true }
                    }
                }
                .padding(8)
            }
            .frame(minWidth: 200, idealWidth: 240, maxWidth: 300, maxHeight: .infinity)
            Group {
                if let v = vehicles.first(where: { $0.persistentModelID == selection }) {
                    VehicleDetail(vehicle: v, open: open).id(v.persistentModelID)
                } else {
                    ContentUnavailableView(vehicles.isEmpty ? "Add a vehicle" : "Select a vehicle", systemImage: "car",
                                           description: Text("Log business, commuting and personal miles, and tag fuel, repairs, insurance and other costs to it from Tag Transactions or the transaction form."))
                }
            }
            // Without a minimum width, the text that wraps here is measured as a tall, thin column and the window grows to fit it.
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showRates) { MileageRatesEditor() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                plan = PlanBox(plan: MileageImport(csv: String(decoding: try Data(contentsOf: url), as: UTF8.self)))
            } catch { message = error.localizedDescription }
        }
        .sheet(item: $plan) { box in
            MileageImportSheet(business: business, plan: box.plan) { summary in
                if selection == nil { selection = vehicles.first?.persistentModelID }
                message = summary
            }
        }
        .confirmationDialog("Delete \(deleting?.name ?? "vehicle")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { v in
            Button("Delete Vehicle", role: .destructive) { delete(v) }
            if v.isActive { Button("Mark Inactive Instead") { v.isActive = false; try? context.save() } }
        } message: { v in Text(deleteMessage(v)) }
        .alert("Vehicles & Mileage", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: { Text(message ?? "") }
        .onAppear {
            if selection == nil { selection = vehicles.first?.persistentModelID }
            if DemoTour.preset("vehicles.import") != nil { plan = PlanBox(plan: MileageImport(csv: DemoTour.mileIQSample)) }
        }
    }

    private func deleteMessage(_ v: Vehicle) -> String {
        let trips = v.trips?.count ?? 0, costs = v.entries?.count ?? 0
        if trips == 0 && costs == 0 { return "It has no trips or transactions." }
        var parts: [String] = []
        if trips > 0 { parts.append("Its \(trips) trip\(trips == 1 ? "" : "s") will be deleted, and their miles come off Schedule C for every year.") }
        if costs > 0 { parts.append("\(costs) transaction\(costs == 1 ? "" : "s") assigned to it will stay in \(business.name), but need a Schedule C line. Payee rules for it are turned off.") }
        parts.append("MacMoney makes a backup first. To keep the history, mark it inactive instead.")
        return parts.joined(separator: " ")
    }

    private func delete(_ v: Vehicle) {
        do {
            if !(v.trips ?? []).isEmpty || !(v.entries ?? []).isEmpty {
                try context.save()
                if FileManager.default.fileExists(atPath: Backup.storeURL.path) { try Backup.make(.manual) }
            }
            selection = vehicles.first { $0.persistentModelID != v.persistentModelID }?.persistentModelID   // close its form first
            try v.delete(from: context)
        } catch { message = error.localizedDescription }
    }

    private func addVehicle() {
        let v = Vehicle(name: "New vehicle")
        v.business = business
        context.insert(v)
        try? context.save()
        selection = v.persistentModelID
    }
}

private struct VehicleDetail: View {
    @Environment(\.modelContext) private var context
    @Environment(\.undoManager) private var undoManager
    @Environment(LedgerIndex.self) private var index
    @Bindable var vehicle: Vehicle
    var open: (PersistentIdentifier, PersistentIdentifier) -> Void
    @State private var show: VehicleActivity.Show = .everything
    @State private var allYears = false
    @State private var activity = VehicleActivity()
    @State private var exporting = false
    @State private var year = Day.year(of: Day.today)
    @State private var newDate = Day.today
    @State private var newMiles = ""
    @State private var newKind: MileageKind = .business
    @State private var newPurpose = ""
    @State private var odometer = ""
    @State private var showGuide = DemoTour.preset("vehicles.guide") != nil
    @State private var selected: Set<PersistentIdentifier> = []
    @State private var deleting: Set<PersistentIdentifier> = []

    /// Only imported drives say where they began and ended.
    private var hasPlaces: Bool { shownTrips.contains { !$0.startPlace.isEmpty || !$0.endPlace.isEmpty } }

    private var trips: [MileageEntry] {
        (vehicle.trips ?? []).filter { Day.year(of: $0.date) == year }.sorted { $0.date > $1.date }
    }

    private var shownTrips: [MileageEntry] { allYears ? (vehicle.trips ?? []).sorted { $0.date > $1.date } : trips }

    private var range: ClosedRange<Date> {
        Day.date(year: allYears ? 1900 : year, month: 1, day: 1)...Day.date(year: allYears ? 2200 : year, month: 12, day: 31)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                TextField("Name", text: $vehicle.name)
                Picker("Deduction method", selection: $vehicle.methodRaw) {
                    Text("Standard mileage rate").tag("standard")
                    Text("Actual expenses × business-use %").tag("actual")
                }
                .help("""
                    Standard mileage rate: business miles × the IRS rate, plus parking and tolls. It generally can't be used for a vehicle that has had Section 179, bonus or MACRS depreciation.
                    Actual expenses: fuel, insurance, repairs and so on × the business share of its miles. Depreciation goes in Assets.
                    Ask your accountant before changing it.
                    """)
                DatePicker("Placed in service", selection: Binding(get: { Day.toLocal(vehicle.placedInService ?? Day.today) },
                                                                  set: { vehicle.placedInService = Day.normalize($0) }), displayedComponents: .date)
                    .help("The day it was ready for business use, as on your return. Payee rules don't assign it anything earlier.")
                Toggle("Active", isOn: $vehicle.isActive)
                    .help("Turn off when you stop using it for the business. Its history stays, and payee rules for it pause.")
            }
            .formStyle(.grouped)
            .frame(height: 200)

            HStack {
                Stepper("Year \(String(year))", value: $year, in: 1990...2100)
                Spacer()
                let totals = (vehicle.trips ?? []).filter { Day.year(of: $0.date) == year }
                ForEach(MileageKind.allCases) { k in
                    Text("\(k.title): \(String(format: "%.1f", Double(totals.filter { $0.kind == k }.reduce(0) { $0 + $1.tenthMiles }) / 10))")
                        .font(.callout).foregroundStyle(.secondary)
                }
                TextField("Odometer total miles for year", text: $odometer)
                    .frame(width: 200)
                    .onSubmit {
                        var t = vehicle.yearTotals
                        t[String(year)] = Int(odometer.replacingOccurrences(of: ",", with: ""))
                        vehicle.yearTotals = t
                        try? context.save()
                    }
                    .help("Total miles driven this year (end minus start odometer). Used for business-use %; otherwise the log total is used.")
            }
            .padding(.horizontal, 12)

            costSummary

            listControls
            if show == .everything || show == .trips {
                HStack {
                    DatePicker("", selection: Binding(get: { Day.toLocal(newDate) }, set: { newDate = Day.normalize($0) }), displayedComponents: .date)
                        .labelsHidden()
                    TextField("Miles", text: $newMiles).frame(width: 80)
                    Picker("", selection: $newKind) { ForEach(MileageKind.allCases) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 120)
                        .help(MileageKind.hint)
                    TextField("Purpose / destination", text: $newPurpose)
                        .help("Why you drove and where to, such as “Client meeting, Main Street”. The IRS expects this for each business drive.")
                    Button("Add Trip") { addTrip() }.disabled(Cents.parse(newMiles) == nil)
                }
                .padding(.horizontal, 12).padding(.bottom, 10)
            }
            if show == .trips {
                FastTable(rows: shownTrips, columns: [
                    FastColumn("Date", width: 84, min: 76, max: 110, monospaced: true, text: { Day.string($0.date) }).sorted { $0.date },
                    FastColumn("Miles", width: 64, min: 56, max: 90, align: .right, monospaced: true, text: { MileageImport.miles($0.tenthMiles) })
                        .sorted { $0.tenthMiles },
                    FastColumn("Type", width: 90, min: 76, max: 120, text: { $0.kind.title },
                               style: { FastCellStyle(dimmed: $0.kind != .business) }).sortedText { $0.kind.title },
                    FastColumn("Purpose", width: 190, min: 90, text: { $0.purpose }, style: { FastCellStyle(tooltip: $0.purpose) }).sortedText { $0.purpose },
                ] + (hasPlaces ? [
                    FastColumn("From", width: 150, min: 70, text: { $0.startPlace }, style: { FastCellStyle(dimmed: true, tooltip: $0.startPlace) })
                        .sortedText { $0.startPlace },
                    FastColumn("To", width: 150, min: 70, text: { $0.endPlace }, style: { FastCellStyle(dimmed: true, tooltip: $0.endPlace) })
                        .sortedText { $0.endPlace },
                ] : []), selection: $selected, autosave: hasPlaces ? "TripsWithPlaces" : "Trips", fitsWidth: true, defaultSort: ("Date", false),
                menu: { ids in [.button(ids.count == 1 ? "Delete Trip…" : "Delete \(ids.count) Trips…") { deleting = ids }] },
                onDelete: { deleting = $0 })
                .id(hasPlaces)   // the table's columns are fixed once it's made
            } else {
                activityTable
            }
        }
        .confirmationDialog(deleting.count == 1 ? "Delete this trip?" : "Delete \(deleting.count) trips?",
                            isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } })) {
            Button("Delete", role: .destructive) {
                for t in (vehicle.trips ?? []) where deleting.contains(t.persistentModelID) { context.delete(t) }
                try? context.save()
                deleting = []
                selected = []
            }
        } message: { Text("Their miles come off this vehicle's totals and Schedule C.") }
        .task(id: "\(index.version)|\(year)|\(allYears)|\(vehicle.methodRaw)|\(String(describing: vehicle.placedInService))|\(shownTrips.count)") {
            activity = VehicleActivity(vehicle: vehicle, range: range, context: context)
        }
        .fileExporter(isPresented: $exporting, document: CSVDocument(text: VehicleActivity.csv(activity.rows(show), vehicle: vehicle.name)),
                      contentType: .commaSeparatedText,
                      defaultFilename: "\(vehicle.name) \(show.rawValue.lowercased()) \(allYears ? "all years" : String(year))") { _ in }
        .onAppear { odometer = vehicle.yearTotals[String(year)].map(String.init) ?? "" }
        .onChange(of: year) { odometer = vehicle.yearTotals[String(year)].map(String.init) ?? "" }
    }

    private var listControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Picker("Show", selection: $show) {
                    ForEach(VehicleActivity.Show.allCases) { s in
                        Text(s == .unassigned && !activity.unassigned.isEmpty ? "\(s.rawValue) (\(activity.unassigned.count))" : s.rawValue).tag(s)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .help("No Vehicle lists this business's car and truck expenses that aren't assigned to any vehicle.")
                Toggle("All years", isOn: $allYears).toggleStyle(.checkbox).fixedSize()
                    .help("List every year. The miles and costs above stay for the year chosen there.")
            }
            HStack {
                Text(listSummary).font(.callout).foregroundStyle(.secondary).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { exporting = true } label: { Label("Export CSV…", systemImage: "square.and.arrow.up") }
                    .fixedSize()
                    .disabled(activity.rows(show).isEmpty)
                    .help("Save this list for a spreadsheet or your accountant")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .onChange(of: show) { selected = [] }
    }

    private var listSummary: String {
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        if show == .unassigned {
            return activity.unassigned.isEmpty ? "Every car and truck expense in this business has a vehicle."
                : "\(count(activity.unassigned.count, "expense")), \(Cents.string(activity.unassignedCents)), on line 9 with no vehicle. Right-click to assign."
        }
        var parts: [String] = []
        if show != .trips {
            parts.append("\(count(activity.costs.count, "cost")), \(Cents.string(activity.countedCents)) counted")
            let left = activity.uncounted
            if !left.isEmpty { parts.append("\(count(left.count, "cost")) not counted (\(Cents.string(left.reduce(0) { $0 + ($1.cents ?? 0) })))") }
        }
        if show != .costs {
            parts.append("\(count(activity.trips.count, "trip")), \(MileageImport.miles(activity.trips.reduce(0) { $0 + ($1.tenthMiles ?? 0) })) miles")
        }
        return parts.joined(separator: " · ")
    }

    private var activityTable: some View {
        FastTable(rows: activity.rows(show), columns: [
            FastColumn("Date", width: 84, min: 76, max: 110, monospaced: true, text: { Day.string($0.date) }).sorted { $0.date },
            FastColumn("Type", width: 150, min: 70, max: 220, text: { $0.type }, style: { FastCellStyle(dimmed: $0.kind == .trip, tooltip: $0.type) })
                .sortedText { $0.type },
            FastColumn("Payee / Purpose", width: 230, min: 80, text: { $0.detail },
                       style: { FastCellStyle(tooltip: $0.memo.isEmpty ? $0.detail : "\($0.detail)\n\($0.memo)") }).sortedText { $0.detail },
            FastColumn("Account", width: 110, min: 46, text: { $0.account }, style: { FastCellStyle(dimmed: true, tooltip: $0.account) })
                .sortedText { $0.account },
            FastColumn("Miles", width: 62, min: 56, max: 90, align: .right, monospaced: true, text: { $0.tenthMiles.map(MileageImport.miles) ?? "" })
                .sorted { $0.tenthMiles ?? -1 },
            FastColumn("Amount", width: 92, min: 84, max: 130, align: .right, monospaced: true, text: { $0.cents.map { Cents.string($0) } ?? "" },
                       style: { FastCellStyle(dimmed: !$0.isCounted) }).sorted { $0.cents ?? .min },
            FastColumn("Note", width: 130, min: 36, text: { $0.note },
                       style: { FastCellStyle(color: $0.note.isEmpty ? nil : .systemOrange, tooltip: $0.note.isEmpty ? nil : $0.note) }).sortedText { $0.note },
        ], selection: $selected, autosave: "VehicleActivity", fitsWidth: true, defaultSort: ("Date", false),
        menu: activityMenu, onDoubleClick: showInRegister)
    }

    private func entries(_ ids: Set<PersistentIdentifier>) -> [Entry] {
        activity.rows(show).filter { ids.contains($0.id) && $0.kind != .trip && !$0.isPurchaseItem }.compactMap { context.model(for: $0.id) as? Entry }
    }

    private func showInRegister(_ row: VehicleActivity.Row) {
        guard let e = entries([row.id]).first, let account = (e.splitParent ?? e).account else { return }
        open((e.splitParent ?? e).persistentModelID, account.persistentModelID)
    }

    private func activityMenu(_ ids: Set<PersistentIdentifier>) -> [FastMenuItem] {
        let rows = activity.rows(show).filter { ids.contains($0.id) }
        let trips = Set(rows.filter { $0.kind == .trip }.map(\.id)), chosen = entries(ids)
        var items: [FastMenuItem] = []
        if !chosen.isEmpty && trips.isEmpty {
            if rows.count == 1 { items += [.button("Show in Register") { showInRegister(rows[0]) }, .separator] }
            let assigned = show != .unassigned
            items.append(.submenu(assigned ? "Type of Cost" : "Assign to \(vehicle.name)", VehicleExpense.allCases.map { k in
                .button(k.title, state: assigned && chosen.allSatisfy { ($0.vehicleExpense ?? .other) == k } ? .on : .off) {
                    VehicleActivity.assign(chosen, to: vehicle, as: k, in: context, undoManager: undoManager)
                    selected = []
                }
            }))
            if assigned {
                items.append(.button("Remove from Vehicle") {
                    VehicleActivity.unassign(chosen, in: context, undoManager: undoManager)
                    selected = []
                })
            }
        } else if !trips.isEmpty && chosen.isEmpty {
            items.append(.button(trips.count == 1 ? "Delete Trip…" : "Delete \(trips.count) Trips…") { deleting = trips })
        } else if rows.contains(where: \.isPurchaseItem) {
            items.append(.button("Set in Purchases", enabled: false) {})
        } else {
            items.append(.button("Select only costs or only trips", enabled: false) {})
        }
        return items
    }

    /// The year's assigned costs, and what to do if they and the miles don't add up to a deduction.
    private var costSummary: some View {
        let range = Day.date(year: year, month: 1, day: 1)...Day.date(year: year, month: 12, day: 31)
        let costs = vehicle.costs(in: range)
        let business = trips.filter { $0.kind == .business }.reduce(0) { $0 + $1.tenthMiles }
        let reminder = Vehicle.reminder(usesStandardRate: vehicle.usesStandardRate, businessTenths: business, costs: costs)
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Costs assigned in \(String(year)): \(Cents.string(costs.values.reduce(0, +)))").monospacedDigit()
                    .help(costs.isEmpty ? "Assign them in Tag Transactions ▸ Vehicle, in a transaction's form, or with a payee rule."
                          : costs.sorted { $0.key.title < $1.key.title }.map { "\($0.key.title): \(Cents.string($0.value))" }.joined(separator: "\n"))
                if let reminder {
                    Label(reminder, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.callout)
            Spacer()
            HelpLink { showGuide = true }.help("How vehicle costs and miles work")
        }
        .padding(.horizontal, 12).padding(.top, 10)
        .sheet(isPresented: $showGuide) { VehicleGuide() }
    }

    private func addTrip() {
        // Reuse the exact cents parser: "12.3" miles -> 1230 hundredths -> 123 tenths.
        guard let hundredths = Cents.parse(newMiles) else { return }
        let t = MileageEntry(date: newDate, tenthMiles: hundredths / 10, kind: newKind, purpose: newPurpose)
        t.vehicle = vehicle
        context.insert(t)
        try? context.save()
        newMiles = ""
        newPurpose = ""
    }
}

private struct MileageRatesEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var rates: [(year: Int, cents: String, late: String)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("IRS Standard Mileage Rates").font(.title2.bold())
            Text("Cents per business mile. The IRS publishes a new rate each year (irs.gov); add it here when announced. Fill in From July 1 only for a year the IRS changed the rate midway, as in 2022 and 2026.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading) {
                GridRow {
                    Text("Year")
                    Text("¢ per mile")
                    Text("From July 1")
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach($rates, id: \.year) { $r in
                    GridRow {
                        Text(String(r.year))
                        TextField("¢/mile", text: $r.cents, prompt: Text("¢/mile")).labelsHidden().frame(width: 100)
                        TextField("From July 1", text: $r.late, prompt: Text("same")).labelsHidden().frame(width: 100)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    // Only what differs from the IRS figures is kept.
                    var all: [Int: Double] = [:], late: [Int: Double] = [:]
                    for r in rates {
                        guard let v = Double(r.cents) else { continue }
                        if v != MileageRates.builtIn[r.year] { all[r.year] = v }
                        let l = Double(r.late) ?? v
                        if l != (all[r.year] == nil ? MileageRates.builtInLate[r.year] : nil) ?? v { late[r.year] = l }
                    }
                    let settings = AppSettings.current(in: context)
                    settings.mileageRates = all
                    settings.lateMileageRates = late
                    try? context.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear {
            let current = MileageRates(AppSettings.current(in: context))
            let now = Day.year(of: Day.today)
            rates = (2015...(now + 1)).reversed().map { y in (y, current.rates[y].map { String($0) } ?? "", current.late[y].map { String($0) } ?? "") }
        }
    }
}
