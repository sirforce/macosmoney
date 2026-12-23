import SwiftUI
import SwiftData

/// Bulk tagging for commingled accounts: filter, select many, then tag as business / personal,
/// assign custom tags, set a Schedule C line, business-use %, or vehicle.
struct TagTransactionsView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Query(sort: \Account.name) private var accountsByName: [Account]
    private var accounts: [Account] { accountsByName.inSidebarOrder }
    @Query(sort: \Vehicle.name) private var vehicles: [Vehicle]
    @Query private var allTags: [Tag]
    let business: Business

    enum Show: String, CaseIterable, Identifiable {
        case all = "All"
        case untagged = "Not tagged"
        case thisBusiness = "This business"
        case needsLine = "This business, no tax line"
        case personal = "Marked personal"
        var id: String { rawValue }
    }

    @State private var accountID: PersistentIdentifier?
    @State private var period: ReportPeriod = .thisYear
    @State private var search = ""
    @State private var show: Show = .all
    @State private var tagFilter = TagFilter()
    @State private var hideTransfers = true
    @State private var selection = Set<PersistentIdentifier>()
    @State private var showQuickTag = false
    @State private var showGuide = false
    @State private var assetRequest: AssetRequest?
    @State private var newTagSelectionIDs: Set<PersistentIdentifier>?

    private var sortedTags: [Tag] { TagStore.sorted(allTags) }

    var body: some View {
        let rows = filtered()
        VStack(alignment: .leading, spacing: 0) {
            filters
            actions(rows)
            Divider()
            FastTable(rows: rows, columns: Self.columns(tagInfo: index.tagInfo), selection: $selection, autosave: "TagTransactions.v2",
                      defaultSort: ("Date", false),
                      menu: { menu(for: $0) })
        }
        .sheet(item: $assetRequest) { CreateAssetSheet(request: $0) }
        .sheet(isPresented: Binding(get: { newTagSelectionIDs != nil }, set: { if !$0 { newTagSelectionIDs = nil } })) {
            let ids = newTagSelectionIDs ?? []
            NewTagSheet(
                title: "New Tag for Selected",
                confirmLabel: "Create & Tag",
                subtitle: "Creates a new tag and applies it to \(ids.count == 1 ? "the selected transaction" : "all \(ids.count) selected transactions")."
            ) { created in
                toggleTag(ids, tagID: created.uuid, add: true)
            }
        }
    }

    private var filters: some View {
        HStack(spacing: 12) {
            Picker("Account", selection: $accountID) {
                Text("All accounts").tag(PersistentIdentifier?.none)
                ForEach(accounts) { Text($0.name).tag(Optional($0.persistentModelID)) }
            }
            .frame(width: 220)
            Picker("Period", selection: $period) {
                ForEach(ReportPeriod.allCases.filter { $0 != .custom }) { Text($0.rawValue).tag($0) }
            }
            .frame(width: 185)
            Picker("Show", selection: $show) {
                ForEach(Show.allCases) { Text($0.rawValue).tag($0) }
            }
            .frame(width: 235)
            TagFilterButton(filter: $tagFilter)
            TextField("Search payee, memo, category, tags", text: $search).textFieldStyle(.roundedBorder)
            Toggle("Hide transfers", isOn: $hideTransfers).toggleStyle(.checkbox)
        }
        .padding(12)
    }

    private func actions(_ rows: [TagRow]) -> some View {
        let selectedSets = selectedEntries(for: selection).map(\.tags)
        return HStack(spacing: 10) {
            Text(selection.isEmpty ? "\(rows.count) transactions — select some (⌘A for all)" : "\(selection.count) selected")
                .foregroundStyle(.secondary)
            Spacer()
            Button { apply { $0.business = business; $0.isPersonal = false } } label: {
                Label("Tag as \(business.name)", systemImage: "briefcase.fill")
            }
            .buttonStyle(.borderedProminent)
            Button("Personal") { apply { $0.business = nil; $0.isPersonal = true } }
            Button { showQuickTag = true } label: { Label("Tags…", systemImage: "tag") }
                .popover(isPresented: $showQuickTag, arrowEdge: .bottom) {
                    QuickTagPopover(
                        count: selection.count,
                        currentSets: selectedSets,
                        onToggle: { tagID, add in toggleTag(selection, tagID: tagID, add: add) },
                        onClearAll: { apply { $0.tags = [] } }
                    )
                }
            Menu("Tax Line") {
                Button("Use category's line") { apply { $0.taxLine = nil } }
                Divider()
                ForEach([TaxLine.Part.income, .expenses, .cogs, .other], id: \.self) { part in
                    Section(part.rawValue) {
                        ForEach(TaxLine.allCases.filter { $0.part == part }) { line in
                            Button(line.label) { apply { $0.taxLine = line } }
                        }
                    }
                }
            }
            .frame(width: 110)
            Menu("Business %") {
                ForEach([100, 90, 80, 75, 60, 50, 40, 25, 10], id: \.self) { p in
                    Button("\(p)%") { apply { $0.businessPercent = p } }
                }
            }
            .frame(width: 120)
            Menu("Vehicle") {
                Button("None") { apply { $0.vehicle = nil; $0.vehicleExpense = nil } }
                ForEach(vehicles.filter { $0.business == business }) { v in
                    Menu(v.name) {
                        ForEach(VehicleExpense.allCases) { k in
                            Button(k.title) { apply { $0.vehicle = v; $0.vehicleExpense = k } }.help(k.hint)
                        }
                    }
                }
                Divider()
                Button("About Vehicle Costs…") { showGuide = true }
            }
            .frame(width: 100)
            .help("Assign costs to one vehicle, by type. Leave Business % at 100%: the vehicle's share comes from its miles. Split shared bills first.")
            .sheet(isPresented: $showGuide) { VehicleGuide() }
            Button("Clear Business") { apply { $0.business = nil; $0.isPersonal = false; $0.taxLine = nil; $0.businessPercent = 100; $0.vehicle = nil; $0.vehicleExpense = nil } }
                .help("Back to the account's default")
        }
        .disabled(selection.isEmpty)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func menu(for ids: Set<PersistentIdentifier>) -> [FastMenuItem] {
        let entries = selectedEntries(for: ids)
        return [
            .button("Tag as \(business.name)") { apply(to: ids) { $0.business = business; $0.isPersonal = false } },
            .button("Personal") { apply(to: ids) { $0.business = nil; $0.isPersonal = true } },
            .separator,
            CreateAssetSheet.menuItem(entries, business: business, in: context) { assetRequest = $0 },
            .separator,
            TagMenuBuilder.submenu(
                allTags: allTags,
                currentSets: entries.map(\.tags),
                onToggle: { tagID, add in toggleTag(ids, tagID: tagID, add: add) },
                onNewTag: { newTagSelectionIDs = ids },
                onClearAll: { apply(to: ids) { $0.tags = [] } }
            ),
        ]
    }

    private func filtered() -> [TagRow] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let range = period.range()
        return index.rows.lazy.filter { r in
            if let accountID, r.accountID != accountID { return false }
            if let range, !range.contains(r.date) { return false }
            if hideTransfers && r.isTransfer { return false }
            if !r.matches(q) { return false }
            if !tagFilter.matches(r.tagIDs) { return false }
            switch show {
            case .all: return true
            case .untagged: return r.businessUUID == nil && !r.isPersonal
            case .thisBusiness: return r.businessUUID == business.uuid
            case .needsLine: return r.businessUUID == business.uuid && r.taxLine.isEmpty
            case .personal: return r.isPersonal
            }
        }
        .map(TagRow.init)
    }

    private func selectedEntries(for ids: Set<PersistentIdentifier>) -> [Entry] {
        ids.compactMap { context.model(for: $0) as? Entry }
    }

    private func apply(to ids: Set<PersistentIdentifier>? = nil, _ change: (Entry) -> Void) {
        for e in selectedEntries(for: ids ?? selection) { change(e) }
        try? context.save()
    }

    private func toggleTag(_ ids: Set<PersistentIdentifier>, tagID: UUID, add: Bool) {
        apply(to: ids) { e in
            var set = e.tags
            if add { set.insert(tagID) } else { set.remove(tagID) }
            e.tags = set
        }
    }
}

extension TagTransactionsView {
    static func columns(tagInfo: [UUID: (name: String, color: TagColor)] = [:]) -> [FastColumn<TagRow>] {
        [
            FastColumn("Date", width: 82, min: 70, monospaced: true) { Day.string($0.date) }
                .sorted(by: { DateOrder(date: $0.date, order: $0.row.order) }),
            FastColumn("Account", width: 130, min: 80) { $0.account } style: { _ in FastCellStyle(color: .secondaryLabelColor) }
                .sortedText { $0.account },
            FastColumn("Payee", width: 170, min: 100) { $0.payee }.sortedText { $0.payee },
            FastColumn("Category", width: 155, min: 80) { $0.category } style: { _ in FastCellStyle(color: .secondaryLabelColor) }
                .sortedText { $0.category },
            FastColumn("Memo", width: 180, min: 80) { $0.memo } style: { FastCellStyle(color: .secondaryLabelColor, tooltip: $0.memo.isEmpty ? nil : $0.memo) }
                .sortedText { $0.memo },
            FastColumn("Tags", width: 145, min: 60, help: "Custom tags · click header to sort") { $0.row.tagNames.joined(separator: ", ") } style: { r in
                FastCellStyle(tags: TagMenuBuilder.pills(for: r.row.tagIDs, info: tagInfo),
                              tooltip: r.row.tagNames.isEmpty ? nil : r.row.tagNames.joined(separator: ", "))
            }
            .sortedTags { $0.row.tagNames },
            FastColumn("Amount", width: 95, min: 70, align: .right, monospaced: true) { Cents.string($0.amount) }
                .sorted(by: { $0.amount }),
            FastColumn("Business", width: 135, min: 80) { r in
                var t = r.row.isPersonal ? "Personal" : r.business
                if r.row.businessPercent != 100 { t += " \(r.row.businessPercent)%" }
                return t
            } style: { r in
                FastCellStyle(color: r.row.isPersonal || r.row.businessFromAccount ? .secondaryLabelColor : nil,
                              tooltip: r.row.businessFromAccount ? "From the account's business" : nil)
            }
            .sortedText { $0.row.isPersonal ? "~Personal" : $0.business },
            FastColumn("Line", width: 65, min: 40) { r in
                (r.taxLine.isEmpty ? "—" : r.taxLine) + (r.row.vehicle.isEmpty ? "" : " 🚗")
            } style: { r in
                FastCellStyle(color: r.taxLine.isEmpty && !r.business.isEmpty ? .systemOrange : (r.row.taxLineExplicit ? nil : .secondaryLabelColor),
                              tooltip: r.row.vehicle.isEmpty ? nil : r.row.vehicle)
            }
            .sortedText { $0.taxLine },
        ]
    }
}

struct TagRow: Identifiable {
    let row: EntryRow
    var id: PersistentIdentifier { row.id }
    var date: Date { row.date }
    var account: String { row.accountName }
    var payee: String { row.payee }
    var category: String { row.category }
    var memo: String { row.memo }
    var amount: Int { row.amount }
    var business: String { row.business }
    var taxLine: String { row.taxLine }
    init(_ row: EntryRow) { self.row = row }
}
