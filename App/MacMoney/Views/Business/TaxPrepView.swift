import SwiftUI
import SwiftData
import AppKit

/// Cross-account Tax Prep hub:
/// - **Review Progress**: per-account checking & credit card review completion with one-click jump to unreviewed rows.
/// - **Pre-Flight Audit**: Schedule C accuracy checklist (missing lines, unreviewed items, ≥$2,500 threshold, meals/travel purpose, duplicates, unlinked purchases).
/// - **Category & Line Matrix**: side-by-side table across checking, credit cards, and purchases.
/// - **Payee Rules**: manage saved auto-classification rules and run them on unreviewed transactions.
/// Plus **Accountant Export Package** (multi-CSV + printable PDF + optional separate NY/State tax tags).
struct TaxPrepView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Environment(\.undoManager) private var undoManager
    @Query(sort: \Business.name) private var businesses: [Business]
    @Query(sort: \PayeeRule.payeePattern) private var rules: [PayeeRule]
    @Query private var allTags: [Tag]

    var initialBusinessUUID: UUID? = nil
    var openEntry: (PersistentIdentifier, PersistentIdentifier) -> Void = { _, _ in }
    var openAccountFiltered: (PersistentIdentifier, BusinessReviewFilter, Int?) -> Void = { _, _, _ in }
    var openPurchase: (UUID) -> Void = { _ in }

    enum Tab: String, CaseIterable, Identifiable {
        case progress = "Review Progress"
        case audit = "Pre-Flight Audit"
        case matrix = "Category & Line Matrix"
        case rules = "Payee Rules"
        var id: String { rawValue }
    }

    @State private var tab: Tab = DemoTour.preset("taxPrep.tab").flatMap(Tab.init(rawValue:)) ?? .audit
    @State private var year = Day.year(of: Day.today) - (DemoTour.preset("business.lastYear") == nil ? 0 : 1)
    @State private var custom = false
    @State private var from = Day.startOfYear(Day.today)
    @State private var to = Day.today
    @State private var selectedBusinessUUID: UUID?
    @State private var audit: TaxPrepAudit?
    @State private var matrixSelection = Set<String>()
    @State private var matrixSearch = ""
    @State private var showExportSheet = false
    @State private var editingRule: PayeeRule?
    @State private var showNewRule = false
    @State private var statusBanner: String?

    private var selectedBusiness: Business? {
        selectedBusinessUUID.flatMap { id in businesses.first { $0.uuid == id } }
    }

    private var activeRange: ClosedRange<Date> {
        PeriodPicker.range(year: year, custom: custom, from: from, to: to)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
            Divider()
            if let statusBanner {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(statusBanner).font(.callout)
                    Spacer()
                    Button("Dismiss") { self.statusBanner = nil }.buttonStyle(.link).font(.callout)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.4))
                Divider()
            }
            Group {
                switch tab {
                case .progress: progressTab
                case .audit: auditTab
                case .matrix: matrixTab
                case .rules: rulesTab
                }
            }
        }
        .navigationTitle("Tax Prep")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            ToolbarItem {
                Button {
                    let added = StateTaxTags.ensureStarterTags(in: context)
                    statusBanner = added == 0
                        ? "NY / State tax starter tags are already in your tag library."
                        : "Added \(added) NY / State tax starter tag(s) (NY Sales Tax, NY State Tax, Estimated Tax, State Adjustment)."
                } label: {
                    Label("Add NY / State Tags", systemImage: "tag.circle")
                }
                .help("Create starter tags for New York / state-specific tax items")
            }
            ToolbarItem {
                Button { showExportSheet = true } label: {
                    Label("Accountant Package…", systemImage: "doc.zipper")
                }
                .buttonStyle(.borderedProminent)
                .disabled(businesses.isEmpty)
                .help("Export Schedule C, P&L, full transaction & purchase detail with receipt names, state-tax items, and a printable PDF summary")
            }
        }
        .onAppear {
            if let initID = initialBusinessUUID { selectedBusinessUUID = initID }
            if let p = DemoTour.preset("taxPrep.editRule") { editingRule = rules.first { $0.payeePattern == p } }
        }
        .task(id: "\(index.version)|\(year)|\(custom)|\(from)|\(to)|\(selectedBusinessUUID?.uuidString ?? "all")") {
            audit = TaxPrepAudit.run(range: activeRange, business: selectedBusiness, context: context)
        }
        .sheet(isPresented: $showExportSheet) {
            AccountantPackageSheet(
                businesses: businesses,
                initialBusinessUUID: selectedBusinessUUID,
                range: activeRange,
                yearLabel: custom ? "custom" : String(year)
            ) { msg in
                statusBanner = msg
            }
        }
        .sheet(isPresented: $showNewRule) {
            PayeeRuleEditor(rule: nil, businesses: businesses)
        }
        .sheet(item: $editingRule) { rule in
            PayeeRuleEditor(rule: rule, businesses: businesses)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            PeriodPicker(year: $year, custom: $custom, from: $from, to: $to)
            Picker("Business", selection: $selectedBusinessUUID) {
                Text("All Businesses").tag(UUID?.none)
                ForEach(businesses) { b in
                    Text(b.isActive ? b.name : "\(b.name) (inactive)").tag(Optional(b.uuid))
                }
            }
            .frame(width: 210)
            Spacer()
            if let audit {
                HStack(spacing: 10) {
                    if audit.isClean {
                        Label("Pre-Flight Audit Clear", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                            .font(.callout.weight(.medium))
                    } else {
                        if audit.problemCount > 0 {
                            Label("\(audit.problemCount) action required", systemImage: "xmark.octagon.fill")
                                .foregroundStyle(.red)
                                .font(.callout.weight(.medium))
                        }
                        if audit.warningCount > 0 {
                            Label("\(audit.warningCount) check(s)", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .font(.callout.weight(.medium))
                        }
                    }
                }
            }
        }
        .padding(12)
    }

    // MARK: - Tab 1: Review Progress

    @ViewBuilder private var progressTab: some View {
        if let audit {
            List {
                Section("Checking & Credit Card Review Progress (\(custom ? "\(Day.string(from)) – \(Day.string(to))" : String(year)))") {
                    ForEach(audit.accounts) { acct in
                        HStack(spacing: 14) {
                            Image(systemName: acct.kind == .creditCard ? "creditcard" : "building.columns")
                                .foregroundStyle(.secondary)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(acct.name).fontWeight(.medium)
                                    if let biz = acct.accountBusinessName {
                                        Text(biz)
                                            .font(.caption)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(.quaternary, in: Capsule())
                                    }
                                }
                                Text("\(acct.reviewed) of \(acct.total) reviewed · \(acct.businessCount) business\(acct.missingLineCount > 0 ? " · \(acct.missingLineCount) missing line" : "")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            ProgressView(value: acct.percentReviewed)
                                .frame(width: 120)
                            if acct.unreviewed > 0 {
                                Button("Review \(acct.unreviewed) Unreviewed…") {
                                    openAccountFiltered(acct.id, .unreviewed, custom ? nil : year)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            } else if acct.missingLineCount > 0 {
                                Button("Fix \(acct.missingLineCount) Missing Lines…") {
                                    openAccountFiltered(acct.id, .missingTaxLine, custom ? nil : year)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            } else {
                                Label("Done", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .font(.callout)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section {
                    HStack {
                        Text("Total unreviewed across all accounts")
                        Spacer()
                        Text("\(audit.totalUnreviewed)")
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundStyle(audit.totalUnreviewed > 0 ? .orange : .green)
                    }
                }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Tab 2: Pre-Flight Audit

    @ViewBuilder private var auditTab: some View {
        if let audit {
            if audit.findings.isEmpty {
                ContentUnavailableView(
                    "Schedule C Pre-Flight Audit Passed",
                    systemImage: "checkmark.seal.fill",
                    description: Text("No missing Schedule C lines, unreviewed transactions, $2,500+ asset flags, missing meal/travel purposes, or duplicates were found for this period.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(audit.findings) { f in
                        Section {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: severityIcon(f.severity))
                                    .foregroundStyle(severityColor(f.severity))
                                    .font(.title3)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(f.title) (\(f.count))").fontWeight(.semibold)
                                    Text(f.detail).font(.callout).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(Cents.string(f.totalCents))
                                    .monospacedDigit()
                                    .fontWeight(.medium)
                            }
                            DisclosureGroup("Show \(min(f.examples.count, 50)) item(s)") {
                                ForEach(f.examples.prefix(50)) { ex in
                                    HStack(spacing: 10) {
                                        Text(Day.string(ex.date)).monospacedDigit().frame(width: 78, alignment: .leading)
                                        Text(ex.title).frame(width: 210, alignment: .leading).lineLimit(1)
                                        Text(ex.detail).foregroundStyle(.secondary).lineLimit(1)
                                        Spacer()
                                        Text(Cents.string(ex.cents)).monospacedDigit().frame(width: 92, alignment: .trailing)
                                        if let pID = ex.purchaseUUID {
                                            Button("Open…") { openPurchase(pID) }.buttonStyle(.link)
                                        } else if let eID = ex.entryID, let aID = ex.accountID {
                                            Button("Open…") { openEntry(eID, aID) }.buttonStyle(.link)
                                        }
                                    }
                                    .font(.callout)
                                }
                            }
                        }
                    }
                }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Tab 3: Category & Tax Line Matrix

    @ViewBuilder private var matrixTab: some View {
        if let audit {
            let q = matrixSearch.trimmingCharacters(in: .whitespaces).lowercased()
            let rows = q.isEmpty ? audit.matrix : audit.matrix.filter {
                $0.category.lowercased().contains(q) || $0.business.lowercased().contains(q) || $0.taxLineLabel.lowercased().contains(q)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    TextField("Filter category, business, or Schedule C line", text: $matrixSearch)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 340)
                    Spacer()
                    Text("\(rows.count) category/line groups · \(rows.reduce(0) { $0 + $1.count }) items · \(Cents.string(rows.reduce(0) { $0 + $1.totalCents }))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(12)
                Divider()
                if rows.isEmpty {
                    ContentUnavailableView("No categorized business items in this period", systemImage: "tablecells")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    FastTable(
                        rows: rows,
                        columns: [
                            FastColumn("Source", width: 85, min: 65) { $0.source } style: { _ in FastCellStyle(color: .secondaryLabelColor) }
                                .sortedText { $0.source },
                            FastColumn("Business", width: 155, min: 80) { $0.business }
                                .sortedText { $0.business },
                            FastColumn("Category / Department", width: 220, min: 100) { $0.category }
                                .sortedText { $0.category },
                            FastColumn("Schedule C Line", width: 280, min: 120) { $0.taxLineLabel } style: { _ in FastCellStyle(color: .secondaryLabelColor) }
                                .sortedText { $0.taxLineCode },
                            FastColumn("Items", width: 70, min: 50, align: .right, monospaced: true) { "\($0.count)" }
                                .sorted(by: { $0.count }, descendingFirst: true),
                            FastColumn("Total", width: 110, min: 80, align: .right, monospaced: true) { Cents.string($0.totalCents) }
                                .sorted(by: { $0.totalCents }, descendingFirst: true),
                        ],
                        selection: $matrixSelection,
                        autosave: "TaxPrepMatrix",
                        defaultSort: ("Total", false)
                    )
                }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Tab 4: Payee Rules

    private var rulesTab: some View {
        let bizNames = Dictionary(businesses.map { ($0.uuid, $0.name) }, uniquingKeysWith: { a, _ in a })
        let tagLookup = TagStore.lookup(allTags)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button { showNewRule = true } label: { Label("New Payee Rule…", systemImage: "plus") }
                Button {
                    let updated = PayeeRuleEngine.runAllRules(in: context, range: activeRange, undoManager: undoManager)
                    statusBanner = updated == 0
                        ? "No transactions in this period needed your enabled rules."
                        : "Applied rules to \(updated) transaction(s) (⌘Z to undo)."
                } label: {
                    Label("Run Rules on Unreviewed (\(custom ? "Range" : String(year)))", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(rules.filter(\.isEnabled).isEmpty)
                .help("Applies your rules to transactions you haven't reviewed. Rules with a vehicle also fill it in on transactions already in that business that have no vehicle or tax line set.")
                Spacer()
                Text("Rules auto-apply on bank import and never overwrite already-reviewed items.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()
            if rules.isEmpty {
                ContentUnavailableView {
                    Label("No Payee Rules yet", systemImage: "wand.and.stars")
                } description: {
                    Text("Save rules for recurring vendors (like Adobe, Sweetwater, or Grocery Store) to automatically assign Business/Personal, Schedule C line, and tags on import — or right-click any transaction ▸ Save Payee Rule.")
                } actions: {
                    Button { showNewRule = true } label: { Label("New Payee Rule…", systemImage: "plus") }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(rules, id: \.uuid) { rule in
                        HStack(spacing: 12) {
                            Toggle("", isOn: Binding(get: { rule.isEnabled }, set: { rule.isEnabled = $0; try? context.save() }))
                                .labelsHidden()
                                .toggleStyle(.checkbox)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(rule.payeePattern).fontWeight(.medium)
                                    Text(rule.matchExact ? "Exact" : "Contains")
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(.quaternary, in: Capsule())
                                }
                                let target: String = {
                                    if let bid = rule.businessUUID { return (bizNames[bid] ?? "Business") + (rule.businessPercent == 100 ? "" : " \(rule.businessPercent)%") }
                                    return rule.isPersonal ? "Personal" : "Tags only"
                                }()
                                let car = businesses.first { $0.uuid == rule.businessUUID }?.vehicles?.first { $0.uuid == rule.vehicleUUID }
                                let carText = car.map { " · \($0.name): \((rule.vehicleExpense ?? .other).title)" + ($0.isActive ? "" : " (vehicle inactive, rule paused)") } ?? ""
                                let lineText = car != nil ? "" : rule.taxLine.map { " · \($0.label)" } ?? ""
                                let tagNames = TagCodec.sortedNames(for: rule.tags, lookup: tagLookup)
                                let tagText = tagNames.isEmpty ? "" : " · Tags: \(tagNames.joined(separator: ", "))"
                                Text("\(target)\(carText)\(lineText)\(tagText)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Edit…") { editingRule = rule }
                            Button(role: .destructive) {
                                context.delete(rule)
                                try? context.save()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
    }

    private func severityIcon(_ s: TaxPrepAudit.AuditFinding.Severity) -> String {
        switch s {
        case .problem: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }

    private func severityColor(_ s: TaxPrepAudit.AuditFinding.Severity) -> Color {
        switch s {
        case .problem: .red
        case .warning: .orange
        case .info: .secondary
        }
    }
}

// MARK: - Payee Rule Editor

struct PayeeRuleEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let rule: PayeeRule?
    let businesses: [Business]

    @State private var pattern = ""
    @State private var matchExact = true
    @State private var assignment: PurchaseItem.Assignment = .untagged
    @State private var taxLine: TaxLine?
    @State private var businessPercent = 100
    @State private var vehicleUUID: UUID?
    @State private var vehicleExpense: VehicleExpense = .fuel
    @State private var showGuide = false
    @State private var tags: Set<UUID> = []
    @State private var isEnabled = true
    @State private var notes = ""

    /// The chosen business's vehicles in use, plus the one the rule already has.
    private var vehicles: [Vehicle] {
        guard case .business(let id) = assignment else { return [] }
        return (businesses.first { $0.uuid == id }?.vehicles ?? [])
            .filter { $0.isActive || $0.uuid == vehicleUUID }.sorted { $0.name < $1.name }
    }

    private var vehicle: Vehicle? { vehicles.first { $0.uuid == vehicleUUID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(rule == nil ? "New Payee Rule" : "Edit Payee Rule").font(.title2.bold())
            Form {
                TextField("Payee name or text", text: $pattern, prompt: Text("e.g. Adobe, Sweetwater, Whole Foods"))
                Picker("Match", selection: $matchExact) {
                    Text("Exact payee name").tag(true)
                    Text("Contains (payee or bank description)").tag(false)
                }
                Picker("Assign to", selection: $assignment) {
                    Text("Leave unassigned (tags only)").tag(PurchaseItem.Assignment.untagged)
                    Text("Personal").tag(PurchaseItem.Assignment.personal)
                    if !businesses.active.isEmpty {
                        Divider()
                        ForEach(businesses.active) { b in
                            Text(b.name).tag(PurchaseItem.Assignment.business(b.uuid))
                        }
                    }
                }
                if !vehicles.isEmpty {
                    Picker("Vehicle", selection: $vehicleUUID) {
                        Text("None").tag(UUID?.none)
                        ForEach(vehicles) { Text($0.isActive ? $0.name : "\($0.name) (inactive)").tag(Optional($0.uuid)) }
                    }
                    .help("For a payee whose charges are always for one vehicle, such as its insurance company.")
                }
                if let vehicle {
                    Picker("Type of cost", selection: $vehicleExpense) {
                        ForEach(VehicleExpense.allCases) { Text($0.title).tag($0) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(vehicleExpense.hint)
                        if let d = vehicle.placedInService { Text("Applies to charges from \(Day.string(d)), when \(vehicle.name) was placed in service.") }
                        Text("Use this only if every charge from the payee is for this vehicle. The tax line and business share come from the vehicle.")
                    }
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if case .business = assignment {
                    Picker("Schedule C Line", selection: $taxLine) {
                        Text("Use category's line").tag(TaxLine?.none)
                        ForEach([TaxLine.Part.income, .expenses, .cogs, .other], id: \.self) { part in
                            Section(part.rawValue) {
                                ForEach(TaxLine.allCases.filter { $0.part == part }) { Text($0.label).tag(TaxLine?.some($0)) }
                            }
                        }
                    }
                    Picker("Business use", selection: $businessPercent) {
                        ForEach([100, 90, 80, 75, 60, 50, 40, 25, 10], id: \.self) { Text("\($0)%").tag($0) }
                    }
                }
                Section("Tags to add") {
                    TagTokenEditor(tags: $tags)
                }
                Toggle("Rule enabled", isOn: $isEnabled)
                TextField("Notes", text: $notes)
            }
            .formStyle(.grouped)
            HStack {
                if vehicle != nil { HelpLink { showGuide = true }.help("How vehicle costs work") }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(rule == nil ? "Add Rule" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(pattern.nilIfBlank == nil)
            }
        }
        .padding(20)
        .frame(width: 500, height: 600)
        .sheet(isPresented: $showGuide) { VehicleGuide() }
        .onAppear {
            guard let r = rule else { return }
            pattern = r.payeePattern
            matchExact = r.matchExact
            assignment = r.assignment
            taxLine = r.taxLine
            businessPercent = r.businessPercent
            vehicleUUID = r.vehicleUUID
            vehicleExpense = r.vehicleExpense ?? .fuel
            tags = r.tags
            isEnabled = r.isEnabled
            notes = r.notes
        }
    }

    private func save() {
        guard let trimmed = pattern.nilIfBlank else { return }
        let target = rule ?? {
            let r = PayeeRule(payeePattern: trimmed)
            context.insert(r)
            return r
        }()
        target.payeePattern = trimmed
        target.matchExact = matchExact
        target.assignment = assignment
        // `vehicle` is nil when the business was changed to one that doesn't own it.
        target.vehicleUUID = vehicle?.uuid
        target.vehicleExpense = vehicle == nil ? nil : vehicleExpense
        target.taxLine = vehicle == nil ? taxLine : nil
        target.businessPercent = vehicle == nil ? businessPercent : 100
        target.tags = tags
        target.isEnabled = isEnabled
        target.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        try? context.save()
        dismiss()
    }
}

// MARK: - Accountant Package Export Sheet

struct AccountantPackageSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allTags: [Tag]

    let businesses: [Business]
    let initialBusinessUUID: UUID?
    let range: ClosedRange<Date>
    let yearLabel: String
    var onExported: (String) -> Void = { _ in }

    @State private var chosenBusinesses = Set<UUID>()
    @State private var stateTagIDs = Set<UUID>()
    @State private var error: String?

    private var sortedTags: [Tag] { TagStore.sorted(allTags) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Export Accountant Package", systemImage: "doc.zipper").font(.title2.bold())
            Text("Creates a folder containing a printable Accountant Summary PDF plus CSV files for Schedule C, Profit & Loss, full transaction & itemized purchase detail (with tags & receipt filenames), vehicles, assets, and optional NY / State tax items.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Form {
                Section("Businesses to include (\(Day.string(range.lowerBound)) – \(Day.string(range.upperBound)))") {
                    ForEach(businesses) { b in
                        Toggle(b.isActive ? b.name : "\(b.name) (inactive)", isOn: Binding(
                            get: { chosenBusinesses.contains(b.uuid) },
                            set: { on in if on { chosenBusinesses.insert(b.uuid) } else { chosenBusinesses.remove(b.uuid) } }
                        ))
                    }
                }
                Section {
                    if sortedTags.isEmpty {
                        Text("No tags yet — click “Add NY / State Tags” on Tax Prep to create starter tags.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(sortedTags, id: \.uuid) { tag in
                            Toggle(isOn: Binding(
                                get: { stateTagIDs.contains(tag.uuid) },
                                set: { on in if on { stateTagIDs.insert(tag.uuid) } else { stateTagIDs.remove(tag.uuid) } }
                            )) {
                                HStack(spacing: 6) {
                                    Circle().fill(tag.color.swiftUIColor).frame(width: 8, height: 8)
                                    Text(tag.name)
                                }
                            }
                        }
                    }
                } header: {
                    Text("State / NY Tax Tags (exported in separate section)")
                }
            }
            .formStyle(.grouped)

            if let error { Text(error).foregroundStyle(.red).font(.callout) }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Choose Folder & Export…") { exportNow() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(chosenBusinesses.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520, height: 500)
        .onAppear {
            if let id = initialBusinessUUID {
                chosenBusinesses = [id]
            } else {
                chosenBusinesses = Set(businesses.active.map(\.uuid))
                if chosenBusinesses.isEmpty { chosenBusinesses = Set(businesses.map(\.uuid)) }
            }
            stateTagIDs = StateTaxTags.suggestedStateTagIDs(in: allTags)
        }
    }

    private func exportNow() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose where to create the Accountant Package folder"
        guard panel.runModal() == .OK, let parent = panel.url else { return }

        let selected = businesses.filter { chosenBusinesses.contains($0.uuid) }
        let folderName = selected.count == 1
            ? "\(selected[0].name) \(yearLabel) Accountant Package"
            : "MacMoney \(yearLabel) Accountant Package"
        let dest = parent.appendingPathComponent(folderName, isDirectory: true)
        do {
            let files = try AccountantExporter.exportPackage(
                for: selected, range: range, stateTagIDs: stateTagIDs, context: context, to: dest
            )
            NSWorkspace.shared.activateFileViewerSelecting([dest])
            onExported("Exported \(files.count) file(s) to “\(folderName)”.")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
