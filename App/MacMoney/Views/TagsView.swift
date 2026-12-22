import SwiftUI
import SwiftData

/// Full tag manager and cross-app tag explorer:
/// - **All Tags** table: list, sort (by name, color, usage, total, notes, created), create, edit, merge, and delete tags.
/// - **By Tag** explorer: inspect every tagged Purchase Item and Register Transaction with deduplicated totals,
///   and add/create/remove tags on selected items directly.
struct TagsView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Query private var allTags: [Tag]
    @Query(sort: \Purchase.date, order: .reverse) private var purchases: [Purchase]
    @Query(sort: \Business.name) private var businesses: [Business]

    var openEntry: (PersistentIdentifier, PersistentIdentifier) -> Void = { _, _ in }
    var openPurchase: (UUID) -> Void = { _ in }

    enum Mode: String, CaseIterable, Identifiable {
        case byTag = "By Tag"
        case allTags = "All Tags"
        var id: String { rawValue }
    }

    enum TagSort: String, CaseIterable, Identifiable {
        case nameAsc = "Name (A–Z)"
        case nameDesc = "Name (Z–A)"
        case mostUsed = "Most Used"
        case leastUsed = "Least Used"
        case color = "Color"
        case newest = "Newest"
        var id: String { rawValue }
    }

    @State private var mode: Mode = DemoTour.preset("tags.mode").flatMap(Mode.init(rawValue:)) ?? .byTag
    @State private var tagSort: TagSort = .nameAsc
    @State private var selectedTagID: UUID?
    @State private var overviewSelection = Set<UUID>()
    @State private var tagSearch = ""
    @State private var showNewTag = false
    @State private var editingTag: Tag?
    @State private var mergingTag: Tag?
    @State private var deletingTag: Tag?

    struct TagSummary: Identifiable {
        let tag: Tag
        var purchaseCount = 0
        var entryCount = 0
        var dedupCount = 0
        var netCents = 0
        var id: UUID { tag.uuid }
        var totalCount: Int { purchaseCount + entryCount - dedupCount }
    }

    private var summaries: [UUID: TagSummary] {
        var out: [UUID: TagSummary] = Dictionary(allTags.map { ($0.uuid, TagSummary(tag: $0)) }, uniquingKeysWith: { a, _ in a })
        var linkedPurchaseTagsByEntry: [UUID: Set<UUID>] = [:]

        for p in purchases {
            var pTags = Set<UUID>()
            for item in p.items ?? [] where !item.isHidden {
                let signed = item.returned ? 0 : -item.amountCents
                for id in item.tags where out[id] != nil {
                    out[id]?.purchaseCount += 1
                    out[id]?.netCents += signed
                    pTags.insert(id)
                }
            }
            if let eid = p.entryUUID, !pTags.isEmpty {
                linkedPurchaseTagsByEntry[eid, default: []].formUnion(pTags)
            }
        }
        for row in index.rows where !row.isVoid {
            let dup = linkedPurchaseTagsByEntry[row.uuid] ?? []
            for id in row.tagIDs where out[id] != nil {
                out[id]?.entryCount += 1
                if dup.contains(id) {
                    out[id]?.dedupCount += 1
                } else {
                    out[id]?.netCents += row.amount
                }
            }
        }
        return out
    }

    private func orderedTags(_ stats: [UUID: TagSummary]) -> [Tag] {
        let q = tagSearch.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = q.isEmpty ? allTags : allTags.filter {
            $0.name.lowercased().contains(q) || $0.notes.lowercased().contains(q)
        }
        return filtered.sorted { a, b in
            switch tagSort {
            case .nameAsc:
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .nameDesc:
                return a.name.localizedStandardCompare(b.name) == .orderedDescending
            case .mostUsed:
                let ca = stats[a.uuid]?.totalCount ?? 0, cb = stats[b.uuid]?.totalCount ?? 0
                return ca != cb ? ca > cb : a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .leastUsed:
                let ca = stats[a.uuid]?.totalCount ?? 0, cb = stats[b.uuid]?.totalCount ?? 0
                return ca != cb ? ca < cb : a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .color:
                return a.color.label != b.color.label
                    ? a.color.label < b.color.label
                    : a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .newest:
                return a.created != b.created ? a.created > b.created : a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
    }

    private var selectedTag: Tag? {
        selectedTagID.flatMap { id in allTags.first { $0.uuid == id } }
    }

    var body: some View {
        let stats = summaries
        let visible = orderedTags(stats)
        Group {
            if allTags.isEmpty {
                emptyState
            } else if mode == .allTags {
                allTagsTable(visible.compactMap { stats[$0.uuid] })
            } else {
                HSplitView {
                    sidebar(visible: visible, stats: stats)
                        .frame(minWidth: 220, idealWidth: 260, maxWidth: 330)
                    if let tag = selectedTag {
                        TagDetailView(
                            tag: tag,
                            allTags: TagStore.sorted(allTags),
                            purchases: purchases,
                            businesses: businesses,
                            openEntry: openEntry,
                            openPurchase: openPurchase,
                            onEdit: { editingTag = tag },
                            onMerge: { mergingTag = tag },
                            onDelete: { deletingTag = tag }
                        )
                        .id(tag.uuid)
                        .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView(
                            "Select a tag",
                            systemImage: "tag",
                            description: Text("Choose a tag on the left to view its items, edit its name/color/notes, or merge and delete it.")
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .navigationTitle("Tags")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
            ToolbarItem {
                Button { showNewTag = true } label: { Label("New Tag", systemImage: "plus") }
                    .help("Create a new tag")
            }
        }
        .onAppear {
            if let wanted = DemoTour.preset("tags.select"),
               let match = allTags.first(where: { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }) {
                selectedTagID = match.uuid
            } else if selectedTagID == nil {
                selectedTagID = TagStore.sorted(allTags).first?.uuid
            }
        }
        .sheet(isPresented: $showNewTag) {
            NewTagSheet(title: "New Tag", confirmLabel: "Create") { created in
                selectedTagID = created.uuid
            }
        }
        .sheet(item: $editingTag) { tag in
            EditTagSheet(tag: tag)
        }
        .sheet(item: $mergingTag) { source in
            MergeTagSheet(source: source, targets: TagStore.sorted(allTags).filter { $0.uuid != source.uuid }) { dest in
                TagStore.merge(source, into: dest, in: context)
                selectedTagID = dest.uuid
            }
        }
        .confirmationDialog(
            "Delete “\(deletingTag?.name ?? "")”?",
            isPresented: Binding(get: { deletingTag != nil }, set: { if !$0 { deletingTag = nil } }),
            presenting: deletingTag
        ) { tag in
            Button("Delete Tag", role: .destructive) {
                if selectedTagID == tag.uuid { selectedTagID = nil }
                TagStore.delete(tag, in: context)
                selectedTagID = TagStore.sorted(allTags).first { $0.uuid != tag.uuid }?.uuid
            }
        } message: { _ in
            Text("The tag will be removed from all purchases and transactions. The items themselves are not deleted.")
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No tags yet", systemImage: "tag")
        } description: {
            Text("Create tags to group purchases and transactions across personal and business accounts. You can also create tags on the fly while tagging any item.")
        } actions: {
            Button { showNewTag = true } label: { Label("New Tag…", systemImage: "plus") }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func allTagsTable(_ rows: [TagSummary]) -> some View {
        let selectedTagForAction = overviewSelection.count == 1
            ? allTags.first { $0.uuid == overviewSelection.first }
            : nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                TextField("Filter tags by name or notes", text: $tagSearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                Spacer()
                Button("Edit…") { if let t = selectedTagForAction { editingTag = t } }
                    .disabled(selectedTagForAction == nil)
                Button("Merge Into…") { if let t = selectedTagForAction { mergingTag = t } }
                    .disabled(selectedTagForAction == nil || allTags.count < 2)
                Button("Delete…", role: .destructive) { if let t = selectedTagForAction { deletingTag = t } }
                    .disabled(selectedTagForAction == nil)
            }
            .padding(12)
            Divider()
            FastTable(
                rows: rows,
                columns: [
                    FastColumn("Tag", width: 200, min: 100) { $0.tag.name } style: { r in
                        FastCellStyle(tags: [FastTagPill(name: r.tag.name, color: r.tag.color.nsColor)], tooltip: r.tag.name)
                    }
                    .sortedText { $0.tag.name },
                    FastColumn("Color", width: 85, min: 60) { $0.tag.color.label } style: { r in
                        FastCellStyle(color: r.tag.color.nsColor)
                    }
                    .sortedText { $0.tag.color.label },
                    FastColumn("Notes", width: 260, min: 100) { $0.tag.notes } style: { r in
                        FastCellStyle(color: .secondaryLabelColor, tooltip: r.tag.notes.isEmpty ? nil : r.tag.notes)
                    }
                    .sortedText { $0.tag.notes },
                    FastColumn("Purchases", width: 85, min: 60, align: .right, monospaced: true) { "\($0.purchaseCount)" }
                        .sorted(by: { $0.purchaseCount }, descendingFirst: true),
                    FastColumn("Transactions", width: 95, min: 70, align: .right, monospaced: true) { "\($0.entryCount)" }
                        .sorted(by: { $0.entryCount }, descendingFirst: true),
                    FastColumn("Items", width: 75, min: 55, align: .right, monospaced: true, help: "Deduplicated total items") { "\($0.totalCount)" }
                        .sorted(by: { $0.totalCount }, descendingFirst: true),
                    FastColumn("Net Total", width: 110, min: 75, align: .right, monospaced: true) { Cents.string($0.netCents) } style: { r in
                        FastCellStyle(color: r.netCents > 0 ? .systemGreen : nil)
                    }
                    .sorted(by: { $0.netCents }),
                    FastColumn("Created", width: 90, min: 75, monospaced: true) { Day.string($0.tag.created) }
                        .sorted(by: { $0.tag.created }, descendingFirst: true),
                ],
                selection: $overviewSelection,
                multipleSelection: false,
                autosave: "TagsOverview",
                defaultSort: ("Tag", true),
                menu: { ids in
                    guard let id = ids.first, let tag = allTags.first(where: { $0.uuid == id }) else { return [] }
                    var m: [FastMenuItem] = [
                        .button("Inspect Tagged Items") { selectedTagID = tag.uuid; mode = .byTag },
                        .button("Edit Tag…") { editingTag = tag },
                    ]
                    if allTags.count > 1 {
                        m.append(.button("Merge Into…") { mergingTag = tag })
                    }
                    m.append(.separator)
                    m.append(.button("Delete Tag…") { deletingTag = tag })
                    return m
                },
                onDoubleClick: { r in
                    selectedTagID = r.tag.uuid
                    mode = .byTag
                }
            )
            Divider()
            HStack {
                Text("\(rows.count) \(rows.count == 1 ? "tag" : "tags") — double-click a tag to inspect its items, or click column headers to sort")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func sidebar(visible: [Tag], stats: [UUID: TagSummary]) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                TextField("Filter tags", text: $tagSearch)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 6) {
                    Text("Sort").font(.caption).foregroundStyle(.secondary)
                    Picker("Sort", selection: $tagSort) {
                        ForEach(TagSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }
            }
            .padding(8)
            Divider()
            List(visible, id: \.uuid, selection: $selectedTagID) { tag in
                HStack(spacing: 8) {
                    Circle().fill(tag.color.swiftUIColor).frame(width: 9, height: 9)
                    Text(tag.name).lineLimit(1)
                    Spacer()
                    let c = stats[tag.uuid]?.totalCount ?? 0
                    if c > 0 {
                        Text("\(c)")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(tag.uuid)
                .contextMenu {
                    Button("Edit Tag…") { editingTag = tag }
                    if allTags.count > 1 {
                        Button("Merge Into…") { mergingTag = tag }
                    }
                    Divider()
                    Button("Delete Tag…", role: .destructive) { deletingTag = tag }
                }
            }
            Divider()
            HStack {
                Button { showNewTag = true } label: {
                    Label("New Tag", systemImage: "plus")
                }
                Spacer()
                Text("\(allTags.count) \(allTags.count == 1 ? "tag" : "tags")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
        }
    }
}

private struct TagDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Environment(\.undoManager) private var undoManager
    @Bindable var tag: Tag
    let allTags: [Tag]
    let purchases: [Purchase]
    let businesses: [Business]
    var openEntry: (PersistentIdentifier, PersistentIdentifier) -> Void
    var openPurchase: (UUID) -> Void
    var onEdit: () -> Void
    var onMerge: () -> Void
    var onDelete: () -> Void

    enum SourceFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case purchases = "Purchases"
        case transactions = "Transactions"
        var id: String { rawValue }
    }

    enum BusinessScope: Hashable {
        case all
        case personal
        case business(UUID)
    }

    @State private var period: ReportPeriod = .allDates
    @State private var scope: BusinessScope = .all
    @State private var sourceFilter: SourceFilter = .all
    @State private var search = ""
    @State private var selection = Set<String>()
    @State private var showQuickTag = false
    @State private var newTagSelectionIDs: Set<String>?

    struct TaggedRow: Identifiable {
        enum Kind {
            case purchaseItem(purchaseUUID: UUID, itemUUID: UUID)
            case entry(entryID: PersistentIdentifier, accountID: PersistentIdentifier?)
        }
        let id: String
        let kind: Kind
        let date: Date
        let vendorOrPayee: String
        let detail: String
        let account: String
        let businessName: String
        /// Schedule C line code ("" = not a business row, "—" = business row with no line yet).
        let line: String
        let amountCents: Int
        let tagIDs: Set<UUID>
        let tagNames: [String]
        let isLinkedDuplicate: Bool
    }

    private var tagLookup: [UUID: Tag] { TagStore.lookup(allTags) }
    private var businessNames: [UUID: String] { Dictionary(businesses.map { ($0.uuid, $0.name) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        let computed = buildRows()
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            filters
            Divider()
            if computed.rows.isEmpty {
                ContentUnavailableView("No matching items", systemImage: "tag",
                                       description: Text("Nothing tagged “\(tag.name)” matches these filters."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FastTable(
                    rows: computed.rows,
                    columns: columns(),
                    selection: $selection,
                    autosave: "TagsItems.v2",
                    defaultSort: ("Date", false),
                    menu: { menu(for: $0, rows: computed.rows) },
                    onDoubleClick: { r in navigate(to: r) }
                )
            }
            Divider()
            footer(computed)
        }
        .sheet(isPresented: Binding(get: { newTagSelectionIDs != nil }, set: { if !$0 { newTagSelectionIDs = nil } })) {
            let ids = newTagSelectionIDs ?? []
            NewTagSheet(
                title: "New Tag for Selected",
                confirmLabel: "Create & Tag",
                subtitle: "Creates a new tag and applies it to \(ids.count == 1 ? "the selected item" : "all \(ids.count) selected items")."
            ) { created in
                toggleTag(on: ids, rows: computed.rows, tagID: created.uuid, add: true)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Circle().fill(tag.color.swiftUIColor).frame(width: 14, height: 14)
                TextField("Tag name", text: $tag.name)
                    .textFieldStyle(.plain)
                    .font(.title2.bold())
                    .onChange(of: tag.name) { try? context.save() }
                Spacer()
                Button("Edit…", action: onEdit)
                if allTags.count > 1 {
                    Button("Merge Into…", action: onMerge)
                }
                Button("Delete…", role: .destructive, action: onDelete)
            }
            HStack(spacing: 10) {
                ForEach(TagColor.allCases) { c in
                    Circle()
                        .fill(c.swiftUIColor)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.primary, lineWidth: tag.color == c ? 2 : 0))
                        .onTapGesture {
                            tag.color = c
                            try? context.save()
                        }
                        .help(c.label)
                }
                Spacer().frame(width: 8)
                TextField("Notes about this tag (optional)", text: $tag.notes)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: tag.notes) { try? context.save() }
            }
        }
        .padding(12)
        .onDisappear { try? context.save() }
    }

    private var filters: some View {
        HStack(spacing: 10) {
            Picker("Period", selection: $period) {
                ForEach(ReportPeriod.allCases.filter { $0 != .custom }) { Text($0.rawValue).tag($0) }
            }
            .frame(width: 175)
            Picker("Business", selection: $scope) {
                Text("All").tag(BusinessScope.all)
                Text("Personal").tag(BusinessScope.personal)
                if !businesses.isEmpty {
                    Divider()
                    ForEach(businesses) { b in
                        Text(b.isActive ? b.name : "\(b.name) (inactive)").tag(BusinessScope.business(b.uuid))
                    }
                }
            }
            .frame(width: 195)
            Picker("Show", selection: $sourceFilter) {
                ForEach(SourceFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            .frame(width: 155)
            TextField("Search items", text: $search).textFieldStyle(.roundedBorder)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func footer(_ result: (rows: [TaggedRow], purchaseCount: Int, entryCount: Int, netCents: Int, dedupCount: Int)) -> some View {
        let selectedRows = result.rows.filter { selection.contains($0.id) }
        return HStack(spacing: 12) {
            Text(selection.isEmpty
                 ? "\(result.rows.count) items (\(result.purchaseCount) purchase, \(result.entryCount) register)"
                 : "\(selection.count) selected")
                .foregroundStyle(.secondary)
            if selection.isEmpty && result.dedupCount > 0 {
                Label("\(result.dedupCount) linked charge(s) deduplicated", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !selectedRows.isEmpty {
                Button {
                    toggleTag(on: selection, rows: result.rows, tagID: tag.uuid, add: false)
                    selection.removeAll()
                } label: {
                    Label("Remove “\(tag.name)”", systemImage: "tag.slash")
                }
                Button { showQuickTag = true } label: {
                    Label("Edit Tags…", systemImage: "tag")
                }
                .popover(isPresented: $showQuickTag, arrowEdge: .top) {
                    QuickTagPopover(
                        count: selectedRows.count,
                        currentSets: selectedRows.map(\.tagIDs),
                        onToggle: { tagID, add in
                            toggleTag(on: selection, rows: result.rows, tagID: tagID, add: add)
                        },
                        onClearAll: {
                            clearAllTags(on: selection, rows: result.rows)
                            selection.removeAll()
                        }
                    )
                }
            }
            Text("Total: \(Cents.string(result.netCents))")
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(result.netCents < 0 ? .red : .primary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func menu(for ids: Set<String>, rows: [TaggedRow]) -> [FastMenuItem] {
        let picked = rows.filter { ids.contains($0.id) }
        guard !picked.isEmpty else { return [] }
        var items: [FastMenuItem] = assignmentMenus(for: picked)
        if !items.isEmpty { items.append(.separator) }
        items += [
            .button("Remove “\(tag.name)” from Selected") {
                toggleTag(on: ids, rows: rows, tagID: tag.uuid, add: false)
                selection.subtract(ids)
            },
            TagMenuBuilder.submenu(
                allTags: allTags,
                currentSets: picked.map(\.tagIDs),
                onToggle: { tagID, add in toggleTag(on: ids, rows: rows, tagID: tagID, add: add) },
                onNewTag: { newTagSelectionIDs = ids },
                onClearAll: {
                    clearAllTags(on: ids, rows: rows)
                    selection.subtract(ids)
                }
            ),
        ]
        if picked.count == 1, let only = picked.first {
            items.append(.separator)
            items.append(.button(
                only.kind.isPurchase ? "Open in Purchases" : "Show in Register"
            ) { navigate(to: only) })
        }
        return items
    }

    /// Business, Schedule C Line and Category submenus. Rows from read-only accounts are left alone.
    private func assignmentMenus(for picked: [TaggedRow]) -> [FastMenuItem] {
        let itemsByUUID = Dictionary(purchases.flatMap { $0.items ?? [] }.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        var entries: [Entry] = []
        var purchaseItems: [PurchaseItem] = []
        for row in picked {
            switch row.kind {
            case .purchaseItem(_, let uuid): if let item = itemsByUUID[uuid] { purchaseItems.append(item) }
            case .entry(let id, _): if let entry = context.model(for: id) as? Entry { entries.append(entry) }
            }
        }
        let edit = TaggedBulkEdit(entries: entries, items: purchaseItems, context: context, undoManager: undoManager)
        guard edit.count > 0 else { return [] }

        func state(_ total: Int, _ hits: Int) -> NSControl.StateValue {
            hits == 0 ? .off : (hits == total ? .on : .mixed)
        }
        func state(entry: (Entry) -> Bool, item: (PurchaseItem) -> Bool) -> NSControl.StateValue {
            state(edit.count, edit.entries.filter(entry).count + edit.items.filter(item).count)
        }
        /// "Business", or "Business (3 of 5)" when some of the selection can't be changed.
        func title(_ name: String, _ n: Int) -> String {
            n == picked.count ? name : "\(name) (\(n) of \(picked.count))"
        }

        var menus: [FastMenuItem] = []
        let active = businesses.active
        if !active.isEmpty {
            menus.append(.submenu(title("Business", edit.count), active.map { b in
                .button(b.name, state: state(entry: { $0.business?.uuid == b.uuid && !$0.isPersonal },
                                             item: { $0.businessUUID == b.uuid })) { edit.setBusiness(b) }
            } + [
                .separator,
                .button("Personal", state: state(entry: { $0.isPersonal }, item: { $0.tag == .personal })) { edit.setPersonal() },
                .button(edit.items.isEmpty ? "Account Default" : (edit.entries.isEmpty ? "Not Reviewed" : "Account Default / Not Reviewed"),
                        state: state(entry: { $0.business == nil && !$0.isPersonal }, item: { $0.tag == .untagged })) { edit.clearBusiness() },
            ]))
        }

        // Purchase items are spending, so income lines are offered only for transactions.
        let parts: [TaxLine.Part] = edit.items.isEmpty ? [.income, .expenses, .cogs, .other] : [.expenses, .cogs, .other]
        menus.append(.submenu(title("Schedule C Line", edit.count), [
            .button(edit.items.isEmpty ? "Use category's line" : (edit.entries.isEmpty ? "No Line" : "Clear Line")) { edit.setTaxLine(nil) },
            .separator,
        ] + parts.flatMap { part in
            TaxLine.allCases.filter { $0.part == part }.map { line in
                FastMenuItem.button(line.label, state: state(entry: { $0.taxLine == line }, item: { $0.taxLine == line })) {
                    edit.setTaxLine(line)
                }
            }
        }))

        let targets = edit.categorizable
        if !targets.isEmpty && !index.categoryNames.isEmpty {
            let counts = Dictionary(grouping: targets, by: { $0.category?.fullName ?? "" }).mapValues(\.count)
            menus.append(.submenu(title("Category", targets.count), [
                .button("None", state: state(targets.count, counts[""] ?? 0)) { edit.setCategory(nil) },
                .separator,
            ] + index.categoryNames.map { name in
                .button(name, state: state(targets.count, counts[name] ?? 0)) {
                    if let category = EntryStore(context: context).category(named: name) { edit.setCategory(category) }
                }
            }))
        }
        return menus
    }

    private func toggleTag(on ids: Set<String>, rows: [TaggedRow], tagID: UUID, add: Bool) {
        let picked = rows.filter { ids.contains($0.id) }
        let itemsByUUID = Dictionary(purchases.flatMap { $0.items ?? [] }.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        for row in picked {
            switch row.kind {
            case .purchaseItem(_, let itemUUID):
                if let item = itemsByUUID[itemUUID] {
                    var set = item.tags
                    if add { set.insert(tagID) } else { set.remove(tagID) }
                    item.tags = set
                }
            case .entry(let entryID, _):
                if let entry = context.model(for: entryID) as? Entry {
                    var set = entry.tags
                    if add { set.insert(tagID) } else { set.remove(tagID) }
                    entry.tags = set
                }
            }
        }
        try? context.save()
    }

    private func clearAllTags(on ids: Set<String>, rows: [TaggedRow]) {
        let picked = rows.filter { ids.contains($0.id) }
        let itemsByUUID = Dictionary(purchases.flatMap { $0.items ?? [] }.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        for row in picked {
            switch row.kind {
            case .purchaseItem(_, let itemUUID):
                itemsByUUID[itemUUID]?.tags = []
            case .entry(let entryID, _):
                if let entry = context.model(for: entryID) as? Entry { entry.tags = [] }
            }
        }
        try? context.save()
    }

    private func buildRows() -> (rows: [TaggedRow], purchaseCount: Int, entryCount: Int, netCents: Int, dedupCount: Int) {
        let range = period.range()
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let lookup = tagLookup
        let bNames = businessNames
        let entryByUUID = Dictionary(index.rows.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })

        var linkedEntriesCoveredByItems = Set<UUID>()
        var rows: [TaggedRow] = []
        var purchaseCount = 0
        var entryCount = 0
        var netCents = 0
        var dedupCount = 0

        if sourceFilter == .all || sourceFilter == .purchases {
            for p in purchases {
                let linked = p.entryUUID.flatMap { entryByUUID[$0] }
                let effectiveDate = linked?.date ?? p.chargeDate
                if let range, !range.contains(effectiveDate) { continue }
                for item in p.sortedItems where !item.isHidden && item.tags.contains(tag.uuid) {
                    if let eid = p.entryUUID { linkedEntriesCoveredByItems.insert(eid) }
                    if !matchesScope(businessUUID: item.businessUUID, isPersonal: item.isPersonal) { continue }
                    let bizName = item.businessUUID.flatMap { bNames[$0] } ?? (item.isPersonal ? "Personal" : "")
                    let acct = linked?.accountName ?? "Unlinked purchase"
                    let names = TagCodec.sortedNames(for: item.tags, lookup: lookup)
                    if !q.isEmpty {
                        let hay = "\(p.vendor) \(item.name) \(item.notes) \(item.purpose) \(acct) \(bizName) \(names.joined(separator: " "))".lowercased()
                        if !hay.contains(q) { continue }
                    }
                    let signed = item.returned ? 0 : -item.amountCents
                    rows.append(TaggedRow(
                        id: "p:\(item.uuid.uuidString)",
                        kind: .purchaseItem(purchaseUUID: p.uuid, itemUUID: item.uuid),
                        date: effectiveDate,
                        vendorOrPayee: p.vendor,
                        detail: item.name,
                        account: acct,
                        businessName: bizName,
                        line: item.isPersonal ? "" : (item.taxLineRaw ?? (item.businessUUID != nil ? "—" : "")),
                        amountCents: signed,
                        tagIDs: item.tags,
                        tagNames: names,
                        isLinkedDuplicate: false
                    ))
                    purchaseCount += 1
                    netCents += signed
                }
            }
        }

        if sourceFilter == .all || sourceFilter == .transactions {
            for r in index.rows where !r.isVoid && r.tagIDs.contains(tag.uuid) {
                if let range, !range.contains(r.date) { continue }
                if !matchesScope(businessUUID: r.businessUUID, isPersonal: r.isPersonal || r.businessUUID == nil) { continue }
                if !q.isEmpty && !r.matches(q) { continue }
                let isDup = sourceFilter == .all && linkedEntriesCoveredByItems.contains(r.uuid)
                rows.append(TaggedRow(
                    id: "e:\(r.uuid.uuidString)",
                    kind: .entry(entryID: r.id, accountID: r.accountID),
                    date: r.date,
                    vendorOrPayee: r.payee,
                    detail: r.category.isEmpty ? r.memo : r.category,
                    account: r.accountName,
                    businessName: r.isPersonal ? "Personal" : r.business,
                    line: lineText(r),
                    amountCents: r.amount,
                    tagIDs: r.tagIDs,
                    tagNames: r.tagNames,
                    isLinkedDuplicate: isDup
                ))
                entryCount += 1
                if isDup { dedupCount += 1 } else { netCents += r.amount }
            }
        }

        return (rows, purchaseCount, entryCount, netCents, dedupCount)
    }

    private func lineText(_ r: EntryRow) -> String {
        if r.isPersonal || r.isTransfer { return "" }
        if r.business.isEmpty { return r.taxLineExplicit ? r.taxLine : "" }
        return r.taxLine.isEmpty ? "—" : r.taxLine
    }

    private func matchesScope(businessUUID: UUID?, isPersonal: Bool) -> Bool {
        switch scope {
        case .all: return true
        case .personal: return businessUUID == nil && isPersonal
        case .business(let id): return businessUUID == id
        }
    }

    private func navigate(to row: TaggedRow) {
        switch row.kind {
        case .purchaseItem(let pUUID, _): openPurchase(pUUID)
        case .entry(let entryID, let accountID):
            if let accountID { openEntry(entryID, accountID) }
        }
    }

    private func columns() -> [FastColumn<TaggedRow>] {
        let lookup = tagLookup
        return [
            FastColumn("", id: "kind", width: 24, min: 20, max: 30, help: "Purchase item or register transaction") { _ in "" } style: { r in
                switch r.kind {
                case .purchaseItem: return FastCellStyle(color: .secondaryLabelColor, symbol: "shippingbox", tooltip: "Purchase item")
                case .entry: return FastCellStyle(color: .secondaryLabelColor, symbol: "banknote", tooltip: r.isLinkedDuplicate ? "Linked register charge (deduplicated in total)" : "Register transaction")
                }
            },
            FastColumn("Date", width: 82, min: 70, monospaced: true) { Day.string($0.date) }
                .sorted(by: { $0.date }),
            FastColumn("Vendor / Payee", width: 165, min: 90) { $0.vendorOrPayee }
                .sortedText { $0.vendorOrPayee },
            FastColumn("Item / Category", width: 230, min: 100) { $0.detail } style: { r in
                FastCellStyle(color: .secondaryLabelColor, dimmed: r.isLinkedDuplicate, tooltip: r.detail)
            }
            .sortedText { $0.detail },
            FastColumn("Account", width: 135, min: 80) { $0.account } style: { _ in FastCellStyle(color: .secondaryLabelColor) }
                .sortedText { $0.account },
            FastColumn("Business", width: 120, min: 70) { $0.businessName } style: { r in
                FastCellStyle(color: r.businessName.isEmpty || r.businessName == "Personal" ? .secondaryLabelColor : nil)
            }
            .sortedText { $0.businessName },
            FastColumn("Line", width: 52, min: 38, help: "Schedule C line") { $0.line } style: { r in
                FastCellStyle(color: r.line == "—" ? .systemOrange : .secondaryLabelColor,
                              tooltip: r.line == "—" ? "No Schedule C line yet" : TaxLine(rawValue: r.line)?.label)
            }
            .sortedText { $0.line },
            FastColumn("Tags", width: 175, min: 80) { $0.tagNames.joined(separator: ", ") } style: { r in
                FastCellStyle(tags: TagMenuBuilder.pills(for: r.tagIDs, lookup: lookup), tooltip: r.tagNames.joined(separator: ", "))
            }
            .sortedTags { $0.tagNames },
            FastColumn("Amount", width: 95, min: 70, align: .right, monospaced: true) { Cents.string($0.amountCents) } style: { r in
                FastCellStyle(color: r.amountCents > 0 ? .systemGreen : nil, dimmed: r.isLinkedDuplicate)
            }
            .sorted(by: { $0.amountCents }),
        ]
    }
}

private extension TagDetailView.TaggedRow.Kind {
    var isPurchase: Bool {
        if case .purchaseItem = self { return true }
        return false
    }
}

private struct EditTagSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let tag: Tag

    @State private var name = ""
    @State private var color: TagColor = .blue
    @State private var notes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit Tag").font(.title2.bold())
            TextField("Tag name", text: $name)
            HStack(spacing: 8) {
                Text("Color").foregroundStyle(.secondary)
                ForEach(TagColor.allCases) { c in
                    Circle()
                        .fill(c.swiftUIColor)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(.primary, lineWidth: color == c ? 2 : 0))
                        .onTapGesture { color = c }
                        .help(c.label)
                }
            }
            TextField("Notes (optional)", text: $notes, axis: .vertical).lineLimit(1...4)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let trimmed = name.nilIfBlank {
                        tag.name = trimmed
                        tag.color = color
                        tag.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                        try? context.save()
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(name.nilIfBlank == nil)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            name = tag.name
            color = tag.color
            notes = tag.notes
        }
    }
}

private struct MergeTagSheet: View {
    @Environment(\.dismiss) private var dismiss
    let source: Tag
    let targets: [Tag]
    let onMerge: (Tag) -> Void

    @State private var destinationID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Merge “\(source.name)”").font(.title2.bold())
            Text("Every purchase item and transaction with “\(source.name)” will be tagged with the chosen tag instead, and “\(source.name)” will be removed.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker("Merge into", selection: $destinationID) {
                ForEach(targets, id: \.uuid) { t in
                    Text(t.name).tag(Optional(t.uuid))
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Merge") {
                    if let id = destinationID, let dest = targets.first(where: { $0.uuid == id }) {
                        onMerge(dest)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(destinationID == nil)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { destinationID = targets.first?.uuid }
    }
}
