import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// One business: Schedule C, Profit & Loss, Purchases, transaction tagging, vehicles, assets, and tax-line setup.
struct BusinessView: View {
    let business: Business
    var open: (PersistentIdentifier, PersistentIdentifier) -> Void = { _, _ in }
    var openPurchase: (UUID) -> Void = { _ in }
    var openTaxPrep: (UUID) -> Void = { _ in }

    enum Tab: String, CaseIterable, Identifiable {
        case scheduleC = "Schedule C"
        case profitLoss = "Profit & Loss"
        case purchases = "Purchases"
        case tag = "Tag Transactions"
        case vehicles = "Vehicles & Mileage"
        case homeOffice = "Home Office"
        case assets = "Assets"
        case taxLines = "Tax Line Setup"
        var id: String { rawValue }
    }

    @State private var tab: Tab = DemoTour.preset("business.tab").flatMap(Tab.init(rawValue:)) ?? .scheduleC
    @State private var editing = false

    /// In the page rather than the toolbar, which hides the whole row when it doesn't fit.
    private var tabs: some View {
        let picker = Picker("Section", selection: $tab) {
            ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
        }
        .labelsHidden()
        return ViewThatFits(in: .horizontal) {
            picker.pickerStyle(.segmented).fixedSize()
            picker.pickerStyle(.menu).fixedSize()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    var body: some View {
        VStack(spacing: 0) {
            tabs
            Divider()
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(business.isActive ? business.name : "\(business.name) (Inactive)")
        .toolbar {
            ToolbarItem {
                Button { editing = true } label: { Label("Business Settings", systemImage: "gearshape") }
            }
        }
        .sheet(isPresented: $editing) { BusinessEditor(business: business) }
    }

    private var page: some View {
        Group {
            switch tab {
            case .scheduleC:
                ScheduleCView(
                    business: business,
                    onFixLines: { tab = .tag },
                    onFixPurchaseLines: { tab = .purchases },
                    onReviewPurchase: openPurchase,
                    onOpenTaxPrep: { openTaxPrep(business.uuid) },
                    onOpenHomeOffice: { tab = .homeOffice }
                )
            case .profitLoss: ProfitLossView(business: business)
            case .purchases: PurchasesView(scopedBusiness: business, open: open)
            case .tag: TagTransactionsView(business: business)
            case .vehicles: VehiclesView(business: business, open: open)
            case .homeOffice: HomeOfficeView(business: business, open: open)
            case .assets: AssetsView(business: business)
            case .taxLines: TaxLineSetupView(business: business)
            }
        }
    }
}

/// Tax year or custom range, shared by the business reports.
struct PeriodPicker: View {
    @Environment(LedgerIndex.self) private var index
    @Binding var year: Int
    @Binding var custom: Bool
    @Binding var from: Date
    @Binding var to: Date

    var body: some View {
        HStack {
            Picker("Tax year", selection: Binding(get: { custom ? 0 : year }, set: { if $0 == 0 { custom = true } else { custom = false; year = $0 } })) {
                ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                Divider()
                Text("Custom range…").tag(0)
            }
            .frame(width: 200)
            if custom {
                DatePicker("From", selection: day($from), displayedComponents: .date)
                DatePicker("To", selection: day($to), displayedComponents: .date)
            }
        }
    }

    private var years: [Int] {
        let now = Day.year(of: Day.today)
        let first = index.rows.first.map { Day.year(of: $0.date) } ?? now
        let last = max(now, index.rows.last.map { Day.year(of: $0.date) } ?? now)
        return Array((first...last).reversed())
    }

    private func day(_ b: Binding<Date>) -> Binding<Date> {
        Binding(get: { Day.toLocal(b.wrappedValue) }, set: { b.wrappedValue = Day.normalize($0) })
    }

    static func range(year: Int, custom: Bool, from: Date, to: Date) -> ClosedRange<Date> {
        if custom { return min(from, to)...max(from, to) }
        return Day.date(year: year, month: 1, day: 1)...Day.date(year: year, month: 12, day: 31)
    }
}

struct BusinessEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let business: Business?
    var onCreated: (Business) -> Void = { _ in }

    @State private var name = ""
    @State private var ein = ""
    @State private var notes = ""
    @State private var isActive = true
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(business == nil ? "Add Business" : "Business Settings").font(.title2.bold())
            Text("Each business gets its own Schedule C. Link business bank accounts to it, or tag individual transactions and purchase items.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                TextField("Name", text: $name)
                TextField("EIN (optional)", text: $ein)
                TextField("Notes", text: $notes, axis: .vertical).lineLimit(1...4)
                if business != nil {
                    Toggle("Active", isOn: $isActive)
                        .help("Inactive businesses are hidden from assignment pickers while keeping historical Schedule C and P&L reports.")
                }
            }
            HStack {
                if business != nil {
                    Button("Delete Business…", role: .destructive) { confirmDelete = true }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(business == nil ? "Add" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(name.nilIfBlank == nil)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear {
            name = business?.name ?? ""
            ein = business?.ein ?? ""
            notes = business?.notes ?? ""
            isActive = business?.isActive ?? true
        }
        .confirmationDialog("Delete \(business?.name ?? "")?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if let business { BusinessStore.delete(business, in: context) }
                dismiss()
            }
        } message: {
            Text("Transactions, purchase items, and accounts stay; they just lose their link to this business. Vehicles and assets stay unassigned.")
        }
    }

    private func save() {
        guard let n = name.nilIfBlank else { return }
        let b = business ?? Business(name: n)
        if business == nil { context.insert(b) }
        b.name = n
        b.ein = ein.nilIfBlank
        b.notes = notes.nilIfBlank
        b.isActive = isActive
        try? context.save()
        if business == nil { onCreated(b) }
        dismiss()
    }
}

// MARK: - Schedule C

struct ScheduleCView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    let business: Business
    var onFixLines: () -> Void
    var onFixPurchaseLines: () -> Void = {}
    var onReviewPurchase: (UUID) -> Void = { _ in }
    var onOpenTaxPrep: () -> Void = {}
    var onOpenHomeOffice: () -> Void = {}

    @State private var year = Day.year(of: Day.today) - (DemoTour.preset("business.lastYear") == nil ? 0 : 1)
    @State private var custom = false
    @State private var from = Day.startOfYear(Day.today)
    @State private var to = Day.today
    @State private var tagFilter = TagFilter()
    @State private var report: ScheduleCReport?
    @State private var audit: TaxPrepAudit?
    @State private var exporting = false
    @State private var showAccountantPackage = false
    @State private var showZero = false
    @State private var assetRequest: AssetRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                PeriodPicker(year: $year, custom: $custom, from: $from, to: $to)
                Toggle("Show empty lines", isOn: $showZero).toggleStyle(.checkbox)
                TagFilterButton(filter: $tagFilter)
                if let audit {
                    Button(action: onOpenTaxPrep) {
                        if audit.isClean {
                            Label("Audit Clear", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                        } else {
                            let count = audit.problemCount + audit.warningCount
                            Label("\(count) Audit \(count == 1 ? "Item" : "Items")", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(audit.problemCount > 0 ? .red : .orange)
                        }
                    }
                    .help("Open Tax Prep Pre-Flight Audit for \(business.name)")
                }
                Spacer()
                Button { showAccountantPackage = true } label: { Label("Accountant Package…", systemImage: "doc.zipper") }
                    .disabled(report == nil)
                Button { exporting = true } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }
                    .disabled(report == nil)
            }
            .padding(12)
            Divider()
            if let report { content(report) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: "\(business.uuid)|\(index.version)|\(year)|\(custom)|\(from)|\(to)|\(tagFilter.hashValue)") {
            let range = PeriodPicker.range(year: year, custom: custom, from: from, to: to)
            report = ScheduleCReport(
                business: business,
                range: range,
                context: context,
                tagFilter: tagFilter
            )
            audit = TaxPrepAudit.run(range: range, business: business, context: context)
        }
        .sheet(item: $assetRequest) { CreateAssetSheet(request: $0) }
        .sheet(isPresented: $showAccountantPackage) {
            AccountantPackageSheet(
                businesses: [business],
                initialBusinessUUID: business.uuid,
                range: PeriodPicker.range(year: year, custom: custom, from: from, to: to),
                yearLabel: custom ? "custom" : String(year)
            )
        }
        .fileExporter(isPresented: $exporting, document: CSVDocument(text: report?.csv() ?? ""), contentType: .commaSeparatedText,
                      defaultFilename: "\(business.name) Schedule C \(custom ? "custom" : String(year))") { _ in }
    }

    private func content(_ r: ScheduleCReport) -> some View {
        List {
            if !r.needsLine.isEmpty {
                let hasPurchaseMissing = r.needsLine.contains(where: \.isPurchaseItem)
                let hasEntryMissing = r.needsLine.contains { !$0.isPurchaseItem }
                Section {
                    HStack {
                        Label("\(r.needsLine.count) business items have no Schedule C line (\(Cents.string(r.needsLine.reduce(0) { $0 + $1.cents })))",
                              systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Spacer()
                        if hasPurchaseMissing {
                            Button("Fix purchase lines…", action: onFixPurchaseLines)
                        }
                        if hasEntryMissing {
                            Button("Assign transaction lines…", action: onFixLines)
                        }
                    }
                    DisclosureGroup("Show them") { itemList(r.needsLine) }
                }
            }
            if !r.unreviewedPurchases.isEmpty {
                Section {
                    HStack {
                        Label("\(r.unreviewedPurchases.count) linked purchase(s) on business accounts haven't been reviewed yet — counted as full charges until itemized",
                              systemImage: "shippingbox.fill").foregroundStyle(.orange)
                        Spacer()
                    }
                    DisclosureGroup("Show unreviewed purchases") {
                        ForEach(r.unreviewedPurchases) { u in
                            HStack(spacing: 10) {
                                Text(Day.string(u.date)).monospacedDigit().frame(width: 76, alignment: .leading)
                                Text(u.vendor).frame(width: 120, alignment: .leading).lineLimit(1)
                                Text("\(u.itemCount) \(u.itemCount == 1 ? "item" : "items")\(u.orderNumber.isEmpty ? "" : " · \(u.orderNumber)")")
                                    .foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                Text(u.account).font(.caption).foregroundStyle(.secondary)
                                Text(Cents.string(u.cents)).monospacedDigit().frame(width: 90, alignment: .trailing)
                                Button("Review…") { onReviewPurchase(u.id) }
                                    .buttonStyle(.link)
                            }
                            .font(.callout)
                        }
                    }
                }
            }
            Section("Part I · Income") {
                lineRow(r, .grossReceipts)
                lineRow(r, .returnsAllowances)
                totalRow("Line 3 · Subtract line 2 from line 1", r.grossReceipts)
                totalRow("Line 4 · Cost of goods sold (Part III)", r.costOfGoodsSold)
                totalRow("Line 5 · Gross profit", r.grossProfit)
                lineRow(r, .otherIncome)
                totalRow("Line 7 · Gross income", r.grossIncome, bold: true)
            }
            if r.costOfGoodsSold != 0 || showZero {
                Section("Part III · Cost of Goods Sold") {
                    ForEach([TaxLine.cogsPurchases, .cogsLabor, .cogsMaterials, .cogsOther]) { lineRow(r, $0) }
                }
            }
            Section("Part II · Expenses") {
                ForEach(TaxLine.allCases.filter { $0.part == .expenses && $0 != .homeOffice }) { line in
                    if showZero || r.cents(line) != 0 { lineRow(r, line) }
                }
                totalRow("Line 28 · Total expenses", r.totalExpenses, bold: true)
                if r.cents(.homeOffice) != 0 || r.homeOffice?.setup.isEmpty == false || showZero {
                    totalRow("Line 29 · Tentative profit (loss)", r.tentativeProfit)
                    homeOfficeRow(r)
                }
                totalRow("Line 31 · Net profit (loss)", r.netProfit, bold: true)
            }
            ForEach(r.vehicles) { v in
                Section("Part IV · \(v.name)") { vehicleSummary(v) }
            }
            if !r.otherExpenseBreakdown.isEmpty {
                Section("Part V · Other expenses") {
                    ForEach(r.otherExpenseBreakdown, id: \.label) { o in
                        HStack { Text(o.label); Spacer(); Text(Cents.string(o.cents)).monospacedDigit() }
                    }
                }
            }
            let tracked = [TaxLine.capitalPurchase, .notDeductible].filter { r.lines[$0] != nil }
            if !tracked.isEmpty {
                Section("Tracked, not deducted") {
                    if !r.missingAssets.isEmpty { MissingAssetsBanner(missing: r.missingAssets) { createAsset(r, r.missingAssets.first) } }
                    ForEach(tracked) { lineRow(r, $0) }
                }
            }
        }
    }

    @ViewBuilder private func lineRow(_ r: ScheduleCReport, _ line: TaxLine) -> some View {
        let total = r.lines[line]
        let amount = line.part == .other ? (total?.cents ?? 0) : r.cents(line)
        DisclosureGroup {
            if line == .meals, let t = total {
                Text("\(Cents.string(t.cents)) spent · 50% deductible").font(.caption).foregroundStyle(.secondary)
            }
            if line == .depreciation {
                ForEach(r.assets) { a in
                    HStack(spacing: 10) {
                        Text(Day.string(a.placedInService)).monospacedDigit().frame(width: 76, alignment: .leading)
                        Text(a.name).frame(width: 240, alignment: .leading).lineLimit(1)
                        Text(a.method).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Text("cost \(Cents.string(a.costCents))").font(.caption).foregroundStyle(.secondary)
                        Text(Cents.string(a.cents)).monospacedDigit().frame(width: 100, alignment: .trailing)
                    }
                    .font(.callout)
                }
            }
            if line == .carTruck, !r.vehicles.isEmpty {
                Text("Includes vehicle worksheet amounts (see Part IV)").font(.caption).foregroundStyle(.secondary)
            }
            if line == .capitalPurchase { equipmentList(r) } else { itemList(total?.items ?? []) }
        } label: {
            HStack {
                Text(line.label)
                Spacer()
                let count = (total?.items.count ?? 0) + (line == .depreciation ? r.assets.count : 0)
                if count > 0 { Text("\(count)").font(.caption).foregroundStyle(.secondary) }
                Text(Cents.string(amount)).monospacedDigit().frame(width: 120, alignment: .trailing)
            }
        }
        .disabled((total?.items.isEmpty ?? true) && line != .carTruck && !(line == .depreciation && !r.assets.isEmpty))
    }

    /// Line 30: the worksheet's figures when a method is chosen, else whatever was put on the line.
    @ViewBuilder private func homeOfficeRow(_ r: ScheduleCReport) -> some View {
        if let h = r.homeOffice, h.isChosen || !h.setup.isEmpty {
            DisclosureGroup {
                ForEach(h.summary, id: \.label) { row in
                    HStack { Text(row.label).foregroundStyle(.secondary); Spacer(); Text(row.value).monospacedDigit() }.font(.callout)
                }
                Button("Open Home Office") { onOpenHomeOffice() }.buttonStyle(.link)
            } label: {
                HStack {
                    Text(TaxLine.homeOffice.label)
                    Spacer()
                    if !h.isChosen { Text("Choose a method in Home Office").font(.caption).foregroundStyle(.orange) }
                    Text(Cents.string(r.cents(.homeOffice))).monospacedDigit().frame(width: 120, alignment: .trailing)
                }
            }
        } else {
            lineRow(r, .homeOffice)
        }
    }

    private func createAsset(_ r: ScheduleCReport, _ p: AssetPurchase?) {
        assetRequest = AssetRequest(business: business, purchases: r.equipment, selected: Set([p?.id].compactMap { $0 }))
    }

    private func equipmentList(_ r: ScheduleCReport) -> some View {
        ForEach(r.equipment) { p in
            HStack(spacing: 10) {
                Text(Day.string(p.date)).monospacedDigit().frame(width: 76, alignment: .leading)
                Text(p.payee).frame(width: 160, alignment: .leading).lineLimit(1)
                Text(p.detail).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                switch r.equipmentStatus[p.id] ?? .missing {
                case .linked(let a): Label(a.name, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary).lineLimit(1).help("In Assets")
                case .looksLike(let a):
                    Button("Looks like \(a.name)…") { createAsset(r, nil) }.buttonStyle(.link).lineLimit(1)
                        .help("An asset with this cost is already in the list. Link them so MacMoney knows.")
                case .missing:
                    if p.cents > 0 { Button("Create Asset…") { createAsset(r, p) }.buttonStyle(.link) }
                }
                Text(Cents.string(p.cents)).monospacedDigit().frame(width: 100, alignment: .trailing)
            }
            .font(.callout)
        }
    }

    private func totalRow(_ title: String, _ cents: Int, bold: Bool = false) -> some View {
        HStack {
            Text(title).fontWeight(bold ? .semibold : .regular)
            Spacer()
            Text(Cents.string(cents)).monospacedDigit().fontWeight(bold ? .semibold : .regular)
                .foregroundStyle(cents < 0 ? .red : .primary)
                .frame(width: 120, alignment: .trailing)
        }
        .padding(.leading, 18)
    }

    private func itemList(_ items: [ScheduleCReport.Item]) -> some View {
        ForEach(items) { i in
            HStack(spacing: 10) {
                Text(Day.string(i.date)).monospacedDigit().frame(width: 76, alignment: .leading)
                if i.isPurchaseItem {
                    Image(systemName: "shippingbox").font(.caption).foregroundStyle(.secondary)
                        .help("Itemized purchase")
                }
                Text(i.payee).frame(width: 160, alignment: .leading).lineLimit(1)
                Text(i.category).foregroundStyle(.secondary).frame(width: 180, alignment: .leading).lineLimit(1)
                Text(i.memo).foregroundStyle(.secondary).lineLimit(1)
                if !i.tags.isEmpty {
                    Text(i.tags.joined(separator: ", "))
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                        .lineLimit(1)
                }
                Spacer()
                if i.percent != 100 { Text("\(i.percent)%").font(.caption).foregroundStyle(.secondary) }
                Text(i.account).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(Cents.string(i.cents)).monospacedDigit().frame(width: 100, alignment: .trailing)
            }
            .font(.callout)
        }
    }

    private func vehicleSummary(_ v: ScheduleCReport.VehicleSummary) -> some View {
        Group {
            HStack { Text("Method"); Spacer(); Text(v.usesStandardRate ? "Standard mileage rate" : "Actual expenses") }
            if let d = v.placedInService { HStack { Text("Placed in service"); Spacer(); Text(Day.string(d)) } }
            HStack { Text("Business miles"); Spacer(); Text(miles(v.businessTenths)).monospacedDigit() }
            HStack { Text("Commuting miles"); Spacer(); Text(miles(v.commutingTenths)).monospacedDigit() }
            HStack { Text("Other miles"); Spacer(); Text(miles(max(0, v.totalTenths - v.businessTenths - v.commutingTenths))).monospacedDigit() }
            HStack { Text("Business use"); Spacer(); Text(v.businessPercent, format: .percent.precision(.fractionLength(1))) }
            ForEach(v.expenses.sorted { $0.key.title < $1.key.title }, id: \.key) { k, c in
                HStack { Text(k.title).foregroundStyle(.secondary); Spacer(); Text(Cents.string(c)).monospacedDigit() }
            }
            if v.usesStandardRate {
                HStack { Text("Standard mileage deduction"); Spacer(); Text(Cents.string(v.standardMileageCents)).monospacedDigit() }
            }
            if !v.missingRateYears.isEmpty {
                Label("No IRS mileage rate set for \(v.missingRateYears.map(String.init).joined(separator: ", ")) — add it under Vehicles & Mileage.",
                      systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if let r = v.reminder { Label(r, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            HStack { Text("Line 9 amount").fontWeight(.semibold); Spacer(); Text(Cents.string(v.line9Cents)).monospacedDigit().fontWeight(.semibold) }
        }
    }

    private func miles(_ tenths: Int) -> String { String(format: "%.1f", Double(tenths) / 10) }
}

/// Side-by-side totals for every business.
struct AllBusinessesView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Query(sort: \Business.name) private var businesses: [Business]
    @State private var year = Day.year(of: Day.today) - (DemoTour.preset("business.lastYear") == nil ? 0 : 1)
    @State private var custom = false
    @State private var from = Day.startOfYear(Day.today)
    @State private var to = Day.today
    @State private var tagFilter = TagFilter()
    @State private var showInactive = false
    @State private var reports: [ScheduleCReport] = []

    private var shownBusinesses: [Business] {
        showInactive ? businesses : businesses.active
    }

    var body: some View {
        VStack(alignment: .leading) {
            HStack(spacing: 12) {
                PeriodPicker(year: $year, custom: $custom, from: $from, to: $to)
                TagFilterButton(filter: $tagFilter)
                if !businesses.archived.isEmpty {
                    Toggle("Show inactive", isOn: $showInactive).toggleStyle(.checkbox)
                }
                Spacer()
            }
            .padding(12)
            Grid(alignment: .trailing, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow {
                    Text("Business").gridColumnAlignment(.leading)
                    Text("Gross income"); Text("Expenses"); Text("Net profit"); Text("Needs a line")
                }
                .font(.caption.bold())
                ForEach(reports, id: \.businessUUID) { r in
                    GridRow {
                        Text(r.business)
                        Text(Cents.string(r.grossIncome)).monospacedDigit()
                        Text(Cents.string(r.grossIncome - r.netProfit)).monospacedDigit()
                        Text(Cents.string(r.netProfit)).monospacedDigit().foregroundStyle(r.netProfit < 0 ? .red : .primary)
                        Text(r.needsLine.isEmpty ? "—" : "\(r.needsLine.count)").foregroundStyle(r.needsLine.isEmpty ? Color.secondary : .orange)
                    }
                }
                Divider()
                GridRow {
                    Text("Total").bold()
                    Text(Cents.string(reports.reduce(0) { $0 + $1.grossIncome })).monospacedDigit().bold()
                    Text(Cents.string(reports.reduce(0) { $0 + $1.grossIncome - $1.netProfit })).monospacedDigit().bold()
                    Text(Cents.string(reports.reduce(0) { $0 + $1.netProfit })).monospacedDigit().bold()
                    Text("")
                }
            }
            .padding(12)
            Spacer()
        }
        .navigationTitle("All Businesses")
        .task(id: "\(index.version)|\(year)|\(custom)|\(from)|\(to)|\(tagFilter.hashValue)|\(showInactive)|\(businesses.map(\.uuid))") {
            let range = PeriodPicker.range(year: year, custom: custom, from: from, to: to)
            reports = shownBusinesses.map { ScheduleCReport(business: $0, range: range, context: context, tagFilter: tagFilter) }
        }
    }
}
