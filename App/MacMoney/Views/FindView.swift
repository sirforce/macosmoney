import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Search and bulk-categorize transactions across every account (open and closed) by text,
/// business/review status, period, or custom tags. Double-click a result to open it in its register.
struct FindView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Environment(\.undoManager) private var undoManager
    @Query(sort: \Business.name) private var businesses: [Business]
    @Query private var allTags: [Tag]
    var open: (_ entry: PersistentIdentifier, _ account: PersistentIdentifier) -> Void

    @State private var query = DemoTour.preset("find.query") ?? ""
    @State private var period: ReportPeriod = .allDates
    @State private var memoOnly = false
    @State private var businessFilter: BusinessReviewFilter = .all
    @State private var tagFilter = TagFilter()
    @State private var selection = Set<PersistentIdentifier>()
    @State private var newTagEntryIDs: Set<PersistentIdentifier>?
    @State private var exporting = false
    @State private var bannerMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let range = period.range()
        let ready = q.count >= 2 || tagFilter.isActive || businessFilter != .all
        let results: [FindRow] = !ready ? [] : index.rows
            .filter { r in
                (q.isEmpty || (memoOnly ? r.memo.lowercased().contains(q) : r.matches(q)))
                    && (range?.contains(r.date) ?? true)
                    && businessFilter.matches(r)
                    && tagFilter.matches(r.tagIDs)
            }
            .map(FindRow.init)
        let total = results.reduce(0) { $0 + $1.row.effect }

        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    TextField("Search for any part of a memo, payee, category, number, amount, or tag", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .font(.title3)
                        .focused($focused)
                    Toggle("Memo only", isOn: $memoOnly).toggleStyle(.checkbox)
                }
                HStack(spacing: 10) {
                    BusinessReviewFilterPicker(businesses: businesses, filter: $businessFilter)
                        .frame(maxWidth: 230)
                    TagFilterButton(filter: $tagFilter)
                    Picker("Period", selection: $period) {
                        ForEach(ReportPeriod.allCases.filter { $0 != .custom }) { Text($0.rawValue).tag($0) }
                    }
                    .frame(maxWidth: 185)
                    if businessFilter != .all || tagFilter.isActive || !query.isEmpty {
                        Button("Clear") {
                            query = ""
                            businessFilter = .all
                            tagFilter.clear()
                        }
                        .buttonStyle(.link)
                    }
                    Spacer()
                    Button { exporting = true } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }
                        .disabled(results.isEmpty)
                }
            }
            .padding(12)
            HStack {
                Text(!ready
                     ? "Type at least 2 characters, or choose a Status or Tag filter"
                     : "\(results.count) transactions · net \(Cents.string(total))")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text("Select rows to bulk assign business, tax line, or tags · double-click to open in register")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            Divider()
            if let bannerMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(bannerMessage).font(.callout)
                    Spacer()
                    Button("Dismiss") { self.bannerMessage = nil }.buttonStyle(.link).font(.callout)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.4))
                Divider()
            }
            FastTable(rows: results, columns: Self.columns(tagInfo: index.tagInfo), selection: $selection, autosave: "Find.v3",
                      defaultSort: ("Date", false), scrollKey: "\(q)|\(businessFilter.hashValue)|\(tagFilter.hashValue)",
                      menu: { menu(for: $0) },
                      onDoubleClick: { r in
                if let account = r.row.accountID { open(r.id, account) }
            })
            if !selection.isEmpty {
                Divider()
                bulkBar
            }
        }
        .navigationTitle("Find Transactions")
        .onAppear { focused = true }
        .fileExporter(isPresented: $exporting, document: CSVDocument(text: LedgerCSVExporter.csv(rows: results.map(\.row))),
                      contentType: .commaSeparatedText, defaultFilename: "Transactions export") { _ in }
        .sheet(isPresented: Binding(get: { newTagEntryIDs != nil }, set: { if !$0 { newTagEntryIDs = nil } })) {
            let ids = newTagEntryIDs ?? []
            NewTagSheet(
                title: ids.count == 1 ? "New Tag for Transaction" : "New Tag for \(ids.count) Transactions",
                confirmLabel: "Create & Tag"
            ) { created in
                bulkChange(ids, "Add Tag") { entry in
                    var set = entry.tags
                    set.insert(created.uuid)
                    entry.tags = set
                }
            }
        }
    }

    private var selectedEntries: [Entry] {
        selection.compactMap { context.model(for: $0) as? Entry }.filter { $0.account?.isReadOnly != true }
    }

    private var bulkBar: some View {
        let entries = selectedEntries
        let net = entries.reduce(0) { $0 + ($1.isVoid ? 0 : $1.amountCents) }
        let payeeNames = Set(entries.compactMap { $0.payee?.name.nilIfBlank })
        let commonPayee = payeeNames.count == 1 ? payeeNames.first : nil
        return BulkEntryActionBar(
            selectedCount: entries.count,
            selectedNetCents: net,
            selectedTagSets: entries.map(\.tags),
            businesses: businesses,
            categories: index.categoryNames,
            samePayeeName: commonPayee,
            onAssignBusiness: { b in bulkChange(selection, "Set Business") { $0.business = b; $0.isPersonal = false } },
            onPersonal: { bulkChange(selection, "Set Personal") { $0.business = nil; $0.isPersonal = true } },
            onAccountDefault: { bulkChange(selection, "Clear Business") { $0.business = nil; $0.isPersonal = false } },
            onTaxLine: { line in bulkChange(selection, "Set Schedule C Line") { $0.taxLine = line } },
            onBusinessPercent: { p in bulkChange(selection, "Set Business %") { $0.businessPercent = p } },
            onToggleTag: { tagID, add in
                bulkChange(selection, "Change Tags") { entry in
                    var set = entry.tags
                    if add { set.insert(tagID) } else { set.remove(tagID) }
                    entry.tags = set
                }
            },
            onClearTags: { bulkChange(selection, "Clear Tags") { $0.tags = [] } },
            onCategory: { name in
                let cat = EntryStore(context: context).category(named: name)
                bulkChange(selection, "Set Category") { e in
                    if !e.isSplit && !e.isTransfer { e.category = cat }
                }
            },
            onApplyPayee: entries.first.map { first in
                {
                    let n = PayeeRuleEngine.applyToUnreviewedSamePayee(from: first, in: context, undoManager: undoManager)
                    bannerMessage = n == 0
                        ? "No other unreviewed transactions found for “\(first.payee?.name ?? "")”."
                        : "Updated \(n) unreviewed transaction(s) for “\(first.payee?.name ?? "")” (⌘Z to undo)."
                }
            },
            onSaveRule: entries.first.map { first in
                {
                    if let r = PayeeRuleEngine.saveRule(from: first, in: context) {
                        bannerMessage = "Saved Payee Rule for “\(r.payeePattern)”."
                    }
                }
            }
        )
    }

    private func bulkChange(_ ids: Set<PersistentIdentifier>, _ actionName: String, _ body: (Entry) -> Void) {
        let targets = ids.compactMap { context.model(for: $0) as? Entry }.filter { $0.account?.isReadOnly != true }
        guard !targets.isEmpty else { return }
        EntryUndo.record(actionName, context: context, undoManager: undoManager, touching: targets, change: {
            targets.forEach(body)
            try? context.save()
        }, result: { targets })
    }

    private func menu(for ids: Set<PersistentIdentifier>) -> [FastMenuItem] {
        let entries = ids.compactMap { context.model(for: $0) as? Entry }.filter { $0.account?.isReadOnly != true }
        guard !entries.isEmpty else { return [] }
        var items: [FastMenuItem] = []
        let active = businesses.active
        if !active.isEmpty {
            items.append(.submenu("Business", active.map { b in
                .button(b.name) { bulkChange(ids, "Set Business") { $0.business = b; $0.isPersonal = false } }
            } + [
                .separator,
                .button("Personal") { bulkChange(ids, "Set Personal") { $0.business = nil; $0.isPersonal = true } },
                .button("Account Default") { bulkChange(ids, "Clear Business") { $0.business = nil; $0.isPersonal = false } },
            ]))
        }
        items.append(.submenu("Schedule C Line", [
            .button("Use category's line") { bulkChange(ids, "Clear Schedule C Line") { $0.taxLine = nil } },
            .separator,
        ] + [TaxLine.Part.income, .expenses, .cogs, .other].flatMap { part in
            TaxLine.allCases.filter { $0.part == part }.map { line in
                FastMenuItem.button(line.label) { bulkChange(ids, "Set Schedule C Line") { $0.taxLine = line } }
            }
        }))
        items.append(TagMenuBuilder.submenu(
            allTags: allTags,
            currentSets: entries.map(\.tags),
            onToggle: { tagID, add in
                bulkChange(ids, "Change Tags") { entry in
                    var set = entry.tags
                    if add { set.insert(tagID) } else { set.remove(tagID) }
                    entry.tags = set
                }
            },
            onNewTag: { newTagEntryIDs = ids },
            onClearAll: { bulkChange(ids, "Clear Tags") { $0.tags = [] } }
        ))
        if entries.count == 1, let only = entries.first, let name = only.payee?.name.nilIfBlank {
            items.append(.separator)
            items.append(.button("Apply to All Unreviewed “\(name)”…") {
                let n = PayeeRuleEngine.applyToUnreviewedSamePayee(from: only, in: context, undoManager: undoManager)
                bannerMessage = n == 0
                    ? "No other unreviewed transactions found for “\(name)”."
                    : "Updated \(n) unreviewed transaction(s) for “\(name)” (⌘Z to undo)."
            })
            items.append(.button("Save Payee Rule for “\(name)”") {
                if let r = PayeeRuleEngine.saveRule(from: only, in: context) {
                    bannerMessage = "Saved Payee Rule for “\(r.payeePattern)”."
                }
            })
        }
        return items
    }
}

extension FindView {
    static func columns(tagInfo: [UUID: (name: String, color: TagColor)] = [:]) -> [FastColumn<FindRow>] {
        [
            FastColumn("Date", width: 82, min: 70, monospaced: true) { Day.string($0.date) }
                .sorted(by: { DateOrder(date: $0.date, order: $0.row.order) }),
            FastColumn("Account", width: 140, min: 80) { $0.account }.sortedText { $0.account },
            FastColumn("Num", width: 52, min: 36) { $0.number }.sortedText { $0.number },
            FastColumn("Payee", width: 170, min: 90) { $0.payee }.sortedText { $0.payee },
            FastColumn("Category", width: 150, min: 70) { $0.category } style: { _ in FastCellStyle(color: .secondaryLabelColor) }
                .sortedText { $0.category },
            FastColumn("Memo", width: 200, min: 80) { $0.memo } style: { FastCellStyle(color: .secondaryLabelColor, tooltip: $0.memo.isEmpty ? nil : $0.memo) }
                .sortedText { $0.memo },
            FastColumn("Business", width: 115, min: 65) { r in
                if r.row.isPersonal { return "Personal" }
                if r.row.business.isEmpty { return "—" }
                return r.row.businessPercent == 100 ? r.row.business : "\(r.row.business) \(r.row.businessPercent)%"
            } style: { r in
                FastCellStyle(color: r.row.isPersonal || r.row.business.isEmpty || r.row.businessFromAccount ? .secondaryLabelColor : nil,
                              bold: !r.row.business.isEmpty && !r.row.isPersonal && !r.row.businessFromAccount)
            }
            .sortedText { $0.row.isPersonal ? "~Personal" : $0.row.business },
            FastColumn("Line", width: 52, min: 38) { r in
                guard !r.row.business.isEmpty && !r.row.isPersonal && !r.row.isTransfer else { return "" }
                return r.row.taxLine.isEmpty ? "—" : r.row.taxLine
            } style: { r in
                let missing = !r.row.business.isEmpty && !r.row.isPersonal && !r.row.isTransfer && r.row.taxLine.isEmpty
                return FastCellStyle(color: missing ? .systemOrange : .secondaryLabelColor)
            }
            .sortedText { $0.row.taxLine },
            FastColumn("Tags", width: 135, min: 60, help: "Custom tags · click header to sort") { $0.row.tagNames.joined(separator: ", ") } style: { r in
                FastCellStyle(tags: TagMenuBuilder.pills(for: r.row.tagIDs, info: tagInfo),
                              tooltip: r.row.tagNames.isEmpty ? nil : r.row.tagNames.joined(separator: ", "))
            }
            .sortedTags { $0.row.tagNames },
            FastColumn("Amount", width: 95, min: 70, align: .right, monospaced: true) { Cents.string($0.amount) } style: { r in
                FastCellStyle(color: r.amount < 0 ? nil : .systemGreen)
            }
            .sorted(by: { $0.amount }),
        ]
    }
}

struct FindRow: Identifiable {
    let row: EntryRow
    var id: PersistentIdentifier { row.id }
    var date: Date { row.date }
    var account: String { row.accountName }
    var number: String { row.number }
    var payee: String { row.payee }
    var category: String { row.category }
    var memo: String { row.memo }
    var amount: Int { row.amount }

    init(_ row: EntryRow) { self.row = row }
}
