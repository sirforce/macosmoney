import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct RegisterRow: Identifiable {
    let row: EntryRow
    let balanceCents: Int
    var id: PersistentIdentifier { row.id }
}

enum RegisterFilter: String, CaseIterable, Identifiable {
    case all = "All transactions"
    case unreconciled = "Unreconciled"
    case unreconciledOrLast30 = "Unreconciled + last 30 days"
    case flagged = "Flagged"
    case uncleared = "Uncleared"
    case last30 = "Last 30 days"
    case last12Months = "Last 12 months"
    case thisYear = "This year"
    case lastYear = "Last year"
    case taxYear = "Tax year…"
    case customRange = "Custom range…"
    case future = "Upcoming (after today)"

    var id: String { rawValue }

    func includes(_ e: EntryRow, today: Date, taxYear: Int = Day.year(of: Day.today),
                  customFrom: Date = Day.startOfYear(Day.today), customTo: Date = Day.today) -> Bool {
        switch self {
        case .all: true
        case .unreconciled: e.status != .reconciled
        // Everything still open, however old, with recent activity that's already reconciled.
        case .unreconciledOrLast30:
            Self.unreconciled.includes(e, today: today) || Self.last30.includes(e, today: today)
        case .flagged: e.isFlagged
        case .uncleared: e.status == .uncleared
        case .last30: e.date >= Day.adding(.day, -30, to: today) && e.date <= today
        case .last12Months: e.date >= Day.adding(.month, -12, to: today) && e.date <= today
        case .thisYear: Day.year(of: e.date) == Day.year(of: today)
        case .lastYear: Day.year(of: e.date) == Day.year(of: today) - 1
        case .taxYear: Day.year(of: e.date) == taxYear
        case .customRange:
            (min(customFrom, customTo)...max(customFrom, customTo)).contains(e.date)
        case .future: e.date > today
        }
    }
}

enum SearchScope: String { case account, all }

struct RegisterView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Environment(\.undoManager) private var undoManager
    let account: Account
    @Binding var focusEntry: PersistentIdentifier?
    /// Optional initial filters when jumping from Tax Prep ("Open Unreviewed in Register").
    var initialReviewFilter: BusinessReviewFilter? = nil
    var initialTaxYear: Int? = nil
    /// Opens an entry in its own register (for results from other accounts).
    var open: (_ entry: PersistentIdentifier, _ account: PersistentIdentifier) -> Void = { _, _ in }
    /// Shows every transaction for a payee (payee, entry it was picked from).
    var showPayee: (_ payee: PersistentIdentifier, _ entry: PersistentIdentifier) -> Void = { _, _ in }
    /// Shows a linked purchase in Purchases.
    var showPurchase: (_ purchase: UUID) -> Void = { _ in }
    @Query(filter: #Predicate<Purchase> { $0.entryUUID != nil }) private var linkedPurchases: [Purchase]
    @AppStorage("register.searchScope") private var searchScope: SearchScope = .account
    @State private var allSelection = Set<PersistentIdentifier>()

    @State private var filter: RegisterFilter = .unreconciled
    @State private var selectedTaxYear: Int = Day.year(of: Day.today)
    @State private var customFrom: Date = Day.startOfYear(Day.today)
    @State private var customTo: Date = Day.today
    @State private var businessFilter: BusinessReviewFilter = .all
    @State private var tagFilter = TagFilter()
    @State private var search = ""
    @State private var selection = Set<PersistentIdentifier>()
    @AppStorage("register.showForm") private var showForm = true
    @State private var pendingDelete = Set<PersistentIdentifier>()
    @State private var flagEditing: Entry?
    @State private var balancing = false
    @State private var settingBalance = false
    @State private var itemizing: PurchaseEditRequest?
    @State private var newTagEntryIDs: Set<PersistentIdentifier>?
    @State private var assetRequest: AssetRequest?
    @State private var showQuickTag = false
    @State private var showQuickBusiness = false
    @State private var exporting = false
    @State private var bannerMessage: String?
    /// Form field to jump into after double-clicking a register cell.
    @State private var formFocus: EntryFormView.Field?
    /// The last single-click on the C column, so a double-click there can take it back.
    @State private var lastToggle: (id: PersistentIdentifier, status: ClearedStatus, dateCleared: Date?, at: Date)?
    /// Set while jumping to an entry, so the temporary "All transactions" isn't remembered.
    @State private var jumping = false
    @Query(sort: \Business.name) private var businesses: [Business]
    @Query private var allTags: [Tag]

    private var availableYears: [Int] {
        let now = Day.year(of: Day.today)
        let first = index.rows.first.map { Day.year(of: $0.date) } ?? now
        let last = max(now, index.rows.last.map { Day.year(of: $0.date) } ?? now)
        return Array((first...last).reversed())
    }

    var body: some View {
        let today = Day.today
        let all = balancedRows()
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        // Searching looks through every transaction in the account, regardless of the view filter.
        let dateOrSearch = q.isEmpty
            ? all.filter { filter.includes($0.row, today: today, taxYear: selectedTaxYear, customFrom: customFrom, customTo: customTo) }
            : all.filter { $0.row.matches(q) }
        let rows = dateOrSearch.filter { r in
            businessFilter.matches(r.row) && (!tagFilter.isActive || tagFilter.matches(r.row.tagIDs))
        }
        let totals = index.totals[account.persistentModelID] ?? AccountTotals()
        let flaggedCount = all.lazy.filter(\.row.isFlagged).count
        let filteredNet = rows.reduce(0) { $0 + $1.row.effect }
        let isFiltered = !q.isEmpty || tagFilter.isActive || businessFilter != .all || filter != .all

        VStack(spacing: 0) {
            if searchScope == .all && !q.isEmpty {
                allAccountsResults(q)
            } else {
                header(totals: totals, shown: rows.count, total: all.count, filteredNet: filteredNet,
                       isFiltered: isFiltered, flagged: flaggedCount,
                       balancedThrough: all.last(where: { $0.row.status == .reconciled })?.row.date)
                filterStrip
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
                table(rows, today: today, key: "\(q.isEmpty ? filter.rawValue : "search")|\(selectedTaxYear)|\(businessFilter.hashValue)|\(tagFilter.hashValue)")
            }
            if !(searchScope == .all && !q.isEmpty) {
                if selection.count > 1 && !account.isReadOnly {
                    Divider()
                    bulkBar
                } else if showForm {
                    Divider()
                    EntryFormView(account: account, entry: singleSelectedEntry, focusRequest: $formFocus) { saved in
                        selection = saved.map { [$0.persistentModelID] } ?? []
                    }
                    .id(singleSelectedEntry?.persistentModelID)
                }
            }
        }
        .navigationTitle(account.name)
        .navigationSubtitle(account.isReadOnly ? "Closed — read only" : account.kind.label)
        .searchable(text: $search, placement: .toolbar,
                    prompt: searchScope == .all ? "Search all accounts" : "Search memo, payee, number, amount, tags")
        .searchScopes($searchScope) {
            Text("This Account").tag(SearchScope.account)
            Text("All Accounts").tag(SearchScope.all)
        }
        .toolbar {
            ToolbarItem {
                Picker("View", selection: $filter) {
                    ForEach(RegisterFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .help("Which transactions to show")
            }
            ToolbarItem {
                TagFilterButton(filter: $tagFilter)
            }
            ToolbarItem {
                Button { showQuickTag = true } label: { Label("Tag Selected", systemImage: "tag.circle") }
                    .help("Add, create, or remove tags on the selected transaction(s) (T)")
                    .disabled(selection.isEmpty || account.isReadOnly)
                    .popover(isPresented: $showQuickTag, arrowEdge: .bottom) {
                        QuickTagPopover(
                            count: selectedEntries.count,
                            currentSets: selectedEntries.map(\.tags),
                            onToggle: { tagID, add in
                                bulkChange(selection, "Change Tags") { entry in
                                    var set = entry.tags
                                    if add { set.insert(tagID) } else { set.remove(tagID) }
                                    entry.tags = set
                                }
                            },
                            onClearAll: {
                                bulkChange(selection, "Clear Tags") { $0.tags = [] }
                            }
                        )
                    }
            }
            ToolbarItem {
                Button { showQuickBusiness = true } label: { Label("Assign Business", systemImage: "briefcase") }
                    .help("Assign selected transaction(s) to a business or personal (B)")
                    .disabled(selection.isEmpty || account.isReadOnly || businesses.active.isEmpty)
                    .popover(isPresented: $showQuickBusiness, arrowEdge: .bottom) {
                        QuickBusinessPopover(
                            count: selectedEntries.count,
                            businesses: businesses.active,
                            onChooseBusiness: { b in bulkChange(selection, "Set Business") { $0.business = b; $0.isPersonal = false } },
                            onPersonal: { bulkChange(selection, "Set Personal") { $0.business = nil; $0.isPersonal = true } },
                            onAccountDefault: { bulkChange(selection, "Clear Business") { $0.business = nil; $0.isPersonal = false } }
                        )
                    }
            }
            ToolbarItem {
                Button { exporting = true } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }
                    .help("Export the currently filtered register rows to CSV")
                    .disabled(rows.isEmpty)
            }
            ToolbarItem {
                Button { balancing = true } label: { Label("Balance Account", systemImage: "checkmark.seal") }
                    .help("Balance this account against a statement")
                    .disabled(account.isReadOnly)
            }
            ToolbarItem {
                Toggle(isOn: $showForm) { Label("Transaction form", systemImage: "rectangle.bottomthird.inset.filled") }
                    .help("Show transaction form")
            }
        }
        .fileExporter(isPresented: $exporting, document: CSVDocument(text: LedgerCSVExporter.csv(rows: rows.map(\.row))),
                      contentType: .commaSeparatedText, defaultFilename: "\(account.name) register") { _ in }
        .confirmationDialog(
            pendingDelete.count == 1 ? "Delete this transaction?" : "Delete \(pendingDelete.count) transactions?",
            isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } })
        ) {
            Button(pendingDelete.count == 1 ? "Delete" : "Delete \(pendingDelete.count) Transactions", role: .destructive) {
                let targets = pendingDelete.compactMap { entry($0) }
                if !targets.isEmpty {
                    let store = EntryStore(context: context)
                    EntryUndo.record(targets.count == 1 ? "Delete Transaction" : "Delete \(targets.count) Transactions",
                                     context: context, undoManager: undoManager, touching: targets,
                                     change: { targets.forEach { store.delete($0) } }, result: { [] })
                }
                selection.subtract(pendingDelete)
                pendingDelete = []
            }
        } message: {
            Text(deleteMessage(pendingDelete))
        }
        .onAppear {
            if let yr = initialTaxYear {
                jumping = true
                selectedTaxYear = yr
                filter = .taxYear
            } else {
                // Each account remembers its own view; closed accounts default to everything.
                let saved = UserDefaults.standard.string(forKey: filterKey).flatMap(RegisterFilter.init(rawValue:))
                filter = DemoTour.preset("register.filter").flatMap(RegisterFilter.init(rawValue:)) ?? saved ?? (account.isReadOnly ? .all : .unreconciled)
            }
            if let bf = initialReviewFilter {
                businessFilter = bf
            }
            applyFocus()
            if let n = DemoTour.preset("register.selectCount").flatMap(Int.init), n > 0 {
                let today = Day.today
                let visible = balancedRows().filter {
                    filter.includes($0.row, today: today, taxYear: selectedTaxYear, customFrom: customFrom, customTo: customTo)
                    && businessFilter.matches($0.row)
                }
                selection = Set(visible.suffix(n).map(\.id))
            }
        }
        .onChange(of: filter) {
            if jumping { jumping = false } else if filter != .taxYear && filter != .customRange {
                UserDefaults.standard.set(filter.rawValue, forKey: filterKey)
            }
        }
        .onChange(of: focusEntry) { applyFocus() }
        .onReceive(NotificationCenter.default.publisher(for: .editFlag)) { note in
            if let id = note.object as? PersistentIdentifier, let e = context.model(for: id) as? Entry, e.account == account { flagEditing = e }
        }
        .sheet(item: $flagEditing) { FlagEditor(entry: $0) }
        .sheet(isPresented: $balancing) { BalanceAccountView(account: account) }
        .sheet(isPresented: $settingBalance) { SetBalanceView(account: account) }
        .sheet(item: $itemizing) { PurchaseEditor(request: $0) }
        .sheet(item: $assetRequest) { CreateAssetSheet(request: $0) }
        .sheet(isPresented: Binding(get: { newTagEntryIDs != nil }, set: { if !$0 { newTagEntryIDs = nil } })) {
            let targetIDs = newTagEntryIDs ?? []
            NewTagSheet(
                title: targetIDs.count == 1 ? "New Tag for Transaction" : "New Tag for \(targetIDs.count) Transactions",
                confirmLabel: "Create & Tag"
            ) { created in
                bulkChange(targetIDs, "Add Tag") { entry in
                    var set = entry.tags
                    set.insert(created.uuid)
                    entry.tags = set
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .setBalance)) { _ in
            if !account.isReadOnly { settingBalance = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .balanceAccount)) { _ in
            if !account.isReadOnly { balancing = true }
        }
    }

    private var filterStrip: some View {
        HStack(spacing: 10) {
            BusinessReviewFilterPicker(businesses: businesses, filter: $businessFilter)
                .frame(maxWidth: 225)
            if filter == .taxYear {
                Picker("Year", selection: $selectedTaxYear) {
                    ForEach(availableYears, id: \.self) { Text(String($0)).tag($0) }
                }
                .frame(width: 115)
            } else if filter == .customRange {
                DatePicker("From", selection: Binding(get: { Day.toLocal(customFrom) }, set: { customFrom = Day.normalize($0) }), displayedComponents: .date)
                DatePicker("To", selection: Binding(get: { Day.toLocal(customTo) }, set: { customTo = Day.normalize($0) }), displayedComponents: .date)
            }
            if businessFilter != .all || tagFilter.isActive {
                Button("Reset Filters") {
                    businessFilter = .all
                    tagFilter.clear()
                }
                .buttonStyle(.link)
                .font(.callout)
            }
            Spacer()
            if !selection.isEmpty {
                let selNet = selectedEntries.reduce(0) { $0 + ($1.isVoid ? 0 : $1.amountCents) }
                Text("\(selection.count) selected · \(Cents.string(selNet))")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else if !account.isReadOnly {
                Text("Shift/⌘-click for multiselect · B business · P personal · T tags")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.background.secondary.opacity(0.6))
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
            showClearedStatus: true,
            showDelete: true,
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
            onStatus: { status in
                bulkChange(selection, "Mark \(status.rawValue.capitalized)") { e in
                    e.status = status
                    e.dateCleared = status == .uncleared ? nil : (e.dateCleared ?? Day.today)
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
                        bannerMessage = "Saved Payee Rule for “\(r.payeePattern)” — will auto-apply on future imports and from Tax Prep ▸ Payee Rules."
                    }
                }
            },
            onDelete: { pendingDelete = selection }
        )
    }

    /// Matches from every account (open and closed), like Find Transactions.
    private func allAccountsResults(_ q: String) -> some View {
        let results = index.rows.filter { $0.matches(q) && businessFilter.matches($0) && tagFilter.matches($0.tagIDs) }.map(FindRow.init)
        let net = results.reduce(0) { $0 + $1.row.effect }
        return VStack(spacing: 0) {
            HStack {
                Label("\(results.count) matches in all accounts · net \(Cents.string(net))", systemImage: "magnifyingglass")
                Spacer()
                Text("Double-click to open in its register").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal).padding(.vertical, 10)
            Divider()
            FastTable(rows: results, columns: FindView.columns(tagInfo: index.tagInfo), selection: $allSelection, autosave: "Find.v3",
                      defaultSort: ("Date", false), scrollKey: q, onDoubleClick: { r in
                if let a = r.row.accountID { open(r.id, a) }
            })
        }
    }

    private var filterKey: String { "register.filter.\(account.uuid.uuidString)" }

    private var selectedEntries: [Entry] {
        selection.compactMap { entry($0) }
    }

    private var singleSelectedEntry: Entry? {
        selection.count == 1 ? selection.first.flatMap { entry($0) } : nil
    }

    private func balancedRows() -> [RegisterRow] {
        var balance = account.openingBalanceCents
        return (index.rowsByAccount[account.persistentModelID] ?? []).map { r in
            balance += r.effect
            return RegisterRow(row: r, balanceCents: balance)
        }
    }

    private func applyFocus() {
        guard let id = focusEntry, index.rowsByAccount[account.persistentModelID]?.contains(where: { $0.id == id }) == true else { return }
        if filter != .all { jumping = true; filter = .all }
        businessFilter = .all
        tagFilter.clear()
        search = ""
        selection = [id]
        focusEntry = nil
    }

    private func deleteMessage(_ ids: Set<PersistentIdentifier>) -> String {
        let entries = ids.compactMap { entry($0) }
        if entries.count == 1, let e = entries.first {
            var parts = ["\(Day.string(e.date))  \(e.payee?.name ?? "")  \(Cents.string(e.amountCents))"]
            if e.isTransfer { parts.append("The matching entry in \(e.transferAccount?.name ?? "the other account") will also be deleted.") }
            if e.moneyId != nil { parts.append("This came from Money; it will come back on the next re-import unless you also delete it in Money.") }
            return parts.joined(separator: "\n\n")
        }
        let total = entries.reduce(0) { $0 + $1.amountCents }
        return "Deletes \(entries.count) transactions (net \(Cents.string(total))). Transfers remove both sides. You can undo with ⌘Z."
    }

    private func header(totals: AccountTotals, shown: Int, total: Int, filteredNet: Int, isFiltered: Bool, flagged: Int, balancedThrough: Date?) -> some View {
        HStack(spacing: 24) {
            stat("Today's balance", totals.today)
            stat("Ending balance", totals.current, help: "Includes entries dated after today")
            stat("Cleared balance", totals.cleared, help: "Opening balance plus cleared and reconciled entries")
            if let d = balancedThrough {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Balanced through").font(.caption).foregroundStyle(.secondary)
                    Text(Day.string(d)).font(.title3)
                }
                .help(lastStatementHelp)
            }
            Spacer()
            if flagged > 0 {
                Button { filter = .flagged; search = "" } label: {
                    Label("\(flagged) flagged", systemImage: "flag.fill").foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help("Show flagged transactions")
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(isFiltered ? "\(shown) of \(total) transactions" : "\(total) transactions")
                    .font(.caption).foregroundStyle(.secondary)
                if isFiltered {
                    Text("Shown net \(Cents.string(filteredNet))")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    /// The newest reconciled transaction is shown; the statement itself goes in the tooltip.
    private var lastStatementHelp: String {
        var lines = ["Date of the newest reconciled transaction."]
        if let d = account.statementDate, let b = account.statementBalanceCents {
            lines.append("Last balanced in MacMoney: \(Day.string(d)) statement, ending \(Cents.string(b)).")
        } else if let d = account.lastReconciledDate {
            let bal = account.lastReconciledBalanceCents.map { ", ending \(Cents.string($0))" } ?? ""
            lines.append("Last statement balanced in Money: \(Day.string(d))\(bal).")
        }
        return lines.joined(separator: "\n")
    }

    private func stat(_ title: String, _ cents: Int, help: String = "") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Cents.string(cents)).font(.title3).monospacedDigit().foregroundStyle(cents < 0 ? .red : .primary)
        }
        .help(help)
    }

    private func table(_ rows: [RegisterRow], today: Date, key: String) -> some View {
        let readOnly = account.isReadOnly
        func dim(_ r: RegisterRow) -> Bool { r.row.date > today }
        let purchases = purchasesByEntry
        let tagInfo = index.tagInfo
        let columns: [FastColumn<RegisterRow>] = [
            FastColumn("", id: "flag", width: 18, min: 18, max: 30, help: "Flag — click to flag or clear") { _ in "" } style: { r in
                let due = r.row.flagDate.map { $0 <= today } ?? false
                var tip = [r.row.flagNote.isEmpty ? "Flagged" : r.row.flagNote]
                if let d = r.row.flagDate { tip.append("Action date: \(Day.string(d))") }
                tip.append("Click to clear · right-click ▸ Edit Flag… for the note")
                return r.row.isFlagged
                    ? FastCellStyle(color: due ? .systemOrange : .systemRed, symbol: "flag.fill", tooltip: tip.joined(separator: "\n"))
                    : FastCellStyle(tooltip: readOnly ? nil : "Click to flag")
            }
            .sorted(by: { $0.row.isFlagged ? 1 : 0 }, descendingFirst: true)
            .onClick { r in toggleFlag(r.id) },
            FastColumn("C", id: "status", width: 20, min: 18, max: 30, align: .center, help: "Cleared / Reconciled — click to toggle cleared") { r in
                r.row.status.marker
            } style: { r in
                FastCellStyle(color: r.row.status == .reconciled ? .secondaryLabelColor : .controlAccentColor, bold: true, dimmed: dim(r))
            }
            .sorted(by: { ClearedStatus.allCases.firstIndex(of: $0.row.status) ?? 0 })
            .onClick { r in toggleCleared(r.id, r.row.status) },
            FastColumn("Num", width: 52, min: 36) { $0.row.number } style: { FastCellStyle(dimmed: dim($0)) }
                .sortedText { $0.row.number },
            FastColumn("Date", width: 82, min: 70, monospaced: true) { Day.string($0.row.date) } style: { FastCellStyle(dimmed: dim($0)) }
                .sorted(by: { DateOrder(date: $0.row.date, order: $0.row.order) }),
            FastColumn("Payee", width: 175, min: 90) { r in
                r.row.isVoid ? "\(r.row.payee)  VOID" : r.row.payee
            } style: { r in
                FastCellStyle(color: r.row.isVoid ? .systemRed : nil, dimmed: dim(r),
                              tooltip: r.row.bankDescription.isEmpty ? nil : "Bank: \(r.row.bankDescription)")
            }
            .sortedText { $0.row.payee },
            FastColumn("", id: "purchaseIcon", width: 18, min: 18, max: 26, help: "Linked purchase or business") { _ in "" } style: { r in
                if let p = purchases[r.row.uuid] {
                    return FastCellStyle(color: p.businessCents > 0 ? .controlAccentColor : .secondaryLabelColor,
                                         symbol: p.businessCents > 0 ? "briefcase.fill" : "shippingbox",
                                         tooltip: PurchaseRules.registerTip(p))
                }
                return r.row.business.isEmpty ? FastCellStyle() : FastCellStyle(
                    color: .secondaryLabelColor, symbol: "briefcase.fill",
                    tooltip: "\(r.row.business)\(r.row.taxLine.isEmpty ? " — no Schedule C line yet" : " · Line \(r.row.taxLine)")")
            },
            FastColumn("Category", width: 150, min: 70) { $0.row.category } style: { FastCellStyle(color: .secondaryLabelColor, dimmed: dim($0)) }
                .sortedText { $0.row.category },
            FastColumn("Memo", width: 210, min: 80) { r in
                r.row.memo.isEmpty ? (purchases[r.row.uuid]?.summary ?? "") : r.row.memo
            } style: { r in
                let p = r.row.memo.isEmpty ? purchases[r.row.uuid] : nil
                return FastCellStyle(color: p != nil ? .tertiaryLabelColor : .secondaryLabelColor, dimmed: dim(r),
                                     tooltip: p.map(PurchaseRules.registerTip) ?? (r.row.memo.isEmpty ? nil : r.row.memo))
            }
            .sortedText { $0.row.memo },
            FastColumn("Business", width: 115, min: 65, help: "Business or Personal status") { r in
                if r.row.isPersonal { return "Personal" }
                if r.row.business.isEmpty { return "—" }
                return r.row.businessPercent == 100 ? r.row.business : "\(r.row.business) \(r.row.businessPercent)%"
            } style: { r in
                FastCellStyle(
                    color: r.row.isPersonal || r.row.business.isEmpty || r.row.businessFromAccount ? .secondaryLabelColor : nil,
                    bold: !r.row.business.isEmpty && !r.row.isPersonal && !r.row.businessFromAccount,
                    dimmed: dim(r),
                    tooltip: r.row.businessFromAccount ? "Inherited from account business" : nil
                )
            }
            .sortedText { r in
                if !r.row.business.isEmpty && !r.row.isPersonal { return "a:\(r.row.business)" }
                if r.row.isPersonal { return "b:Personal" }
                return "c:"
            },
            FastColumn("Line", width: 52, min: 38, help: "Schedule C tax line") { r in
                guard !r.row.business.isEmpty && !r.row.isPersonal && !r.row.isTransfer else { return "" }
                return r.row.taxLine.isEmpty ? "—" : r.row.taxLine
            } style: { r in
                let missing = !r.row.business.isEmpty && !r.row.isPersonal && !r.row.isTransfer && r.row.taxLine.isEmpty
                return FastCellStyle(
                    color: missing ? .systemOrange : (r.row.taxLineExplicit ? nil : .secondaryLabelColor),
                    dimmed: dim(r),
                    tooltip: missing ? "No Schedule C line set" : (r.row.taxLine.isEmpty ? nil : "Schedule C Line \(r.row.taxLine)")
                )
            }
            .sortedText { $0.row.taxLine },
            FastColumn("Tags", width: 135, min: 60, help: "Custom tags · click header to sort") { $0.row.tagNames.joined(separator: ", ") } style: { r in
                FastCellStyle(dimmed: dim(r),
                              tags: TagMenuBuilder.pills(for: r.row.tagIDs, info: tagInfo),
                              tooltip: r.row.tagNames.isEmpty ? nil : r.row.tagNames.joined(separator: ", "))
            }
            .sortedTags { $0.row.tagNames },
            FastColumn("Payment", width: 84, min: 60, align: .right, monospaced: true) { r in
                r.row.amount < 0 ? Cents.plain(r.row.amount) : ""
            } style: { FastCellStyle(strikethrough: $0.row.isVoid, dimmed: dim($0)) }
                .sorted(by: { $0.row.amount < 0 ? -$0.row.amount : 0 }, descendingFirst: true),
            FastColumn("Deposit", width: 84, min: 60, align: .right, monospaced: true) { r in
                r.row.amount > 0 ? Cents.plain(r.row.amount) : ""
            } style: { FastCellStyle(strikethrough: $0.row.isVoid, dimmed: dim($0)) }
                .sorted(by: { max(0, $0.row.amount) }, descendingFirst: true),
            FastColumn("Balance", width: 98, min: 70, align: .right, monospaced: true) { Cents.string($0.balanceCents) } style: { r in
                FastCellStyle(color: r.balanceCents < 0 ? .systemRed : nil, dimmed: dim(r))
            }
            .sorted(by: { $0.balanceCents }),
        ]
        return FastTable(rows: rows, columns: columns,
                         selection: $selection,
                         multipleSelection: true, autosave: "Register.v3", scrollToEnd: true, scrollKey: key,
                         menu: { ids in
                             guard !ids.isEmpty else { return [] }
                             let singleHeader = ids.count == 1 ? payeeItems(ids.first!) : []
                             return readOnly ? singleHeader : singleHeader + menuItems(for: ids)
                         },
                         onCellDoubleClick: { r, column in editInForm(r.id, column: column) },
                         onDelete: { ids in if !readOnly && !ids.isEmpty { pendingDelete = ids } },
                         onKey: { key, ids in handleKey(key, ids: ids) })
    }

    private func handleKey(_ key: String, ids: Set<PersistentIdentifier>) -> Bool {
        guard !account.isReadOnly, !ids.isEmpty else { return false }
        switch key.lowercased() {
        case "p":
            bulkChange(ids, "Set Personal") { $0.business = nil; $0.isPersonal = true }
            return true
        case "t":
            showQuickTag = true
            return true
        case "b":
            if let biz = account.business, biz.isActive {
                bulkChange(ids, "Set Business") { $0.business = biz; $0.isPersonal = false }
                return true
            }
            let active = businesses.active
            if active.count == 1, let only = active.first {
                bulkChange(ids, "Set Business") { $0.business = only; $0.isPersonal = false }
                return true
            } else if active.count > 1 {
                showQuickBusiness = true
                return true
            }
            return false
        default:
            return false
        }
    }

    private func entry(_ id: PersistentIdentifier) -> Entry? { context.model(for: id) as? Entry }

    private func change(_ id: PersistentIdentifier, _ actionName: String = "Change Transaction", _ body: (Entry) -> Void) {
        guard !account.isReadOnly, let e = entry(id) else { return }
        EntryUndo.change(actionName, e, context: context, undoManager: undoManager, body)
    }

    private func bulkChange(_ ids: Set<PersistentIdentifier>, _ actionName: String, _ body: (Entry) -> Void) {
        guard !account.isReadOnly else { return }
        let targets = ids.compactMap { entry($0) }
        guard !targets.isEmpty else { return }
        EntryUndo.record(actionName, context: context, undoManager: undoManager, touching: targets, change: {
            targets.forEach(body)
            try? context.save()
        }, result: { targets })
    }

    private func toggleFlag(_ id: PersistentIdentifier) { change(id, "Flag") { $0.isFlagged.toggle() } }

    /// Double-clicking a cell selects the entry and puts the keyboard in the matching form field.
    private func editInForm(_ id: PersistentIdentifier, column: String) -> Bool {
        let field: EntryFormView.Field? = switch column {
        case "Payee": .payee
        case "Date": .date
        case "Category": .category
        case "Num": .number
        case "Memo": .memo
        case "Payment", "Deposit": .amount
        case "status": .status
        default: nil
        }
        guard let field, !account.isReadOnly else { return false }
        if field == .status { undoClickToggle(id) }
        selection = [id]
        showForm = true
        formFocus = field
        return true
    }

    /// The first click of a double-click on the C column toggled cleared; put it back.
    private func undoClickToggle(_ id: PersistentIdentifier) {
        defer { lastToggle = nil }
        guard let t = lastToggle, t.id == id, Date().timeIntervalSince(t.at) <= NSEvent.doubleClickInterval + 0.2 else { return }
        // Take the click back off the undo stack rather than adding a second change on top of it.
        if let undoManager, undoManager.canUndo, undoManager.groupingLevel == 0, undoManager.undoActionName == "Mark Cleared" {
            undoManager.undo()
            return
        }
        change(id) { $0.status = t.status; $0.dateCleared = t.dateCleared }
    }

    /// Clicking toggles uncleared <-> cleared. Reconciled entries change only via the context menu.
    private func toggleCleared(_ id: PersistentIdentifier, _ status: ClearedStatus) {
        lastToggle = nil
        guard status != .reconciled else { return }
        change(id, "Mark Cleared") { e in
            lastToggle = (id, e.status, e.dateCleared, Date())
            e.status = status == .cleared ? .uncleared : .cleared
            e.dateCleared = e.status == .cleared ? Day.today : nil
        }
    }

    /// "Show All Transactions for …", available in every register, including closed ones.
    private func payeeItems(_ id: PersistentIdentifier) -> [FastMenuItem] {
        guard let e = entry(id) else { return [] }
        var items: [FastMenuItem] = []
        if let purchase = purchasesByEntry[e.uuid] {
            items.append(.button("Show Purchase (\(purchase.vendor))") { showPurchase(purchase.uuid) })
            if let url = purchase.webURL {
                items.append(.button(purchase.webLabel) { NSWorkspace.shared.open(url) })
            }
        } else if e.amountCents < 0 && !e.isSplitLine && e.transferAccount == nil {
            items.append(.button("Itemize Purchase…") { itemizing = PurchaseEditRequest(charge: e) })
        }
        if let p = e.payee {
            items.append(.button("Show All Transactions for “\(p.name)”") { showPayee(p.persistentModelID, id) })
        }
        return items.isEmpty ? [] : items + [.separator]
    }

    private var purchasesByEntry: [UUID: Purchase] {
        Dictionary(linkedPurchases.compactMap { p in p.entryUUID.map { ($0, p) } }, uniquingKeysWith: { a, _ in a })
    }

    private func menuItems(for ids: Set<PersistentIdentifier>) -> [FastMenuItem] {
        let entries = ids.compactMap { entry($0) }
        guard !entries.isEmpty else { return [] }
        var items: [FastMenuItem] = []
        let active = businesses.active
        if !active.isEmpty {
            items.append(.submenu("Business", active.map { b in
                let hits = entries.filter { $0.business?.uuid == b.uuid && !$0.isPersonal }.count
                let state: NSControl.StateValue = hits == 0 ? .off : (hits == entries.count ? .on : .mixed)
                return .button(b.name, state: state) {
                    bulkChange(ids, "Set Business") { $0.business = b; $0.isPersonal = false }
                }
            } + [
                .separator,
                .button("Personal", state: stateFor(entries) { $0.isPersonal }) {
                    bulkChange(ids, "Set Personal") { $0.business = nil; $0.isPersonal = true }
                },
                .button("Account Default", state: stateFor(entries) { $0.business == nil && !$0.isPersonal }) {
                    bulkChange(ids, "Clear Business") { $0.business = nil; $0.isPersonal = false }
                },
            ]))
        }
        items.append(.submenu("Schedule C Line", [
            .button("Use category's line") { bulkChange(ids, "Clear Schedule C Line") { $0.taxLine = nil } },
            .separator,
        ] + [TaxLine.Part.income, .expenses, .cogs, .other].flatMap { part in
            TaxLine.allCases.filter { $0.part == part }.map { line in
                FastMenuItem.button(line.label, state: stateFor(entries) { $0.taxLine == line }) {
                    bulkChange(ids, "Set Schedule C Line") { $0.taxLine = line }
                }
            }
        }))
        items.append(.submenu("Business %", [100, 90, 80, 75, 60, 50, 40, 25, 10].map { p in
            .button("\(p)%", state: stateFor(entries) { $0.businessPercent == p }) {
                bulkChange(ids, "Set Business %") { $0.businessPercent = p }
            }
        }))
        let owners = Set(entries.map { $0.effectiveBusiness?.uuid })
        if owners.count == 1, let owner = entries.first?.effectiveBusiness {
            items.append(CreateAssetSheet.menuItem(entries, business: owner, in: context) { assetRequest = $0 })
        }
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
            onClearAll: {
                bulkChange(ids, "Clear Tags") { $0.tags = [] }
            }
        ))

        if entries.count == 1, let only = entries.first, let payeeName = only.payee?.name.nilIfBlank {
            items.append(.separator)
            items.append(.button("Apply to All Unreviewed “\(payeeName)”…") {
                let n = PayeeRuleEngine.applyToUnreviewedSamePayee(from: only, in: context, undoManager: undoManager)
                bannerMessage = n == 0
                    ? "No other unreviewed transactions found for “\(payeeName)”."
                    : "Updated \(n) unreviewed transaction(s) for “\(payeeName)” (⌘Z to undo)."
            })
            items.append(.button("Save Payee Rule for “\(payeeName)”") {
                if let r = PayeeRuleEngine.saveRule(from: only, in: context) {
                    bannerMessage = "Saved Payee Rule for “\(r.payeePattern)”."
                }
            })
        }

        items.append(.separator)
        items.append(.submenu("Mark As", ClearedStatus.allCases.map { s in
            .button(s.rawValue.capitalized, state: stateFor(entries) { $0.status == s }) {
                bulkChange(ids, "Mark \(s.rawValue.capitalized)") { $0.status = s; $0.dateCleared = s == .uncleared ? nil : ($0.dateCleared ?? Day.today) }
            }
        }))
        if entries.count == 1, let e = entries.first, let id = ids.first {
            items += [
                .button(e.isFlagged ? "Clear Flag" : "Add Flag") { toggleFlag(id) },
                .button("Edit Flag…") { flagEditing = e },
                .button(e.isVoid ? "Unvoid" : "Void") { change(id, e.isVoid ? "Unvoid" : "Void") { $0.isVoid.toggle() } },
            ]
        } else {
            items += [
                .button("Add Flag") { bulkChange(ids, "Add Flag") { $0.isFlagged = true } },
                .button("Clear Flag") { bulkChange(ids, "Clear Flag") { $0.isFlagged = false } },
            ]
        }
        items += [
            .separator,
            .button(entries.count == 1 ? "Delete…" : "Delete \(entries.count) Transactions…") { pendingDelete = ids },
        ]
        return items
    }

    private func stateFor(_ entries: [Entry], _ predicate: (Entry) -> Bool) -> NSControl.StateValue {
        let hits = entries.filter(predicate).count
        if hits == 0 { return .off }
        return hits == entries.count ? .on : .mixed
    }
}

/// Date with Money's same-day order as a tie-break, so sorting by date keeps the register order.
struct DateOrder: Comparable {
    let date: Date
    let order: Int
    static func < (a: DateOrder, b: DateOrder) -> Bool { (a.date, a.order) < (b.date, b.order) }
}

extension Notification.Name {
    static let editFlag = Notification.Name("editFlag")
    static let balanceAccount = Notification.Name("balanceAccount")
    static let setBalance = Notification.Name("setBalance")
}

/// Flag with its note and optional action date (Money's "Flag for follow up").
struct FlagEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let entry: Entry
    @State private var note = ""
    @State private var hasDate = false
    @State private var date = Day.today

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Flag", systemImage: "flag.fill").font(.title2.bold()).foregroundStyle(.red)
            Text("\(Day.string(entry.date))  \(entry.payee?.name ?? "")  \(Cents.string(entry.amountCents))").foregroundStyle(.secondary)
            TextField("Note (e.g. auto-pay scheduled 11/1)", text: $note, axis: .vertical).lineLimit(1...4)
            Toggle("Action date", isOn: $hasDate)
            if hasDate {
                DatePicker("Date", selection: Binding(get: { Day.toLocal(date) }, set: { date = Day.normalize($0) }), displayedComponents: .date)
            }
            HStack {
                if entry.isFlagged {
                    Button("Clear Flag", role: .destructive) {
                        entry.isFlagged = false
                        try? context.save()
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Flag") {
                    entry.isFlagged = true
                    entry.flagNote = note.nilIfBlank
                    entry.flagDate = hasDate ? date : nil
                    try? context.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 420)
        .onAppear {
            note = entry.flagNote ?? ""
            hasDate = entry.flagDate != nil
            date = entry.flagDate ?? entry.date
        }
    }
}
