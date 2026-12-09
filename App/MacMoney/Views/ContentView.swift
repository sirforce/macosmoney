import SwiftUI
import SwiftData

enum SidebarItem: Hashable {
    case account(PersistentIdentifier)
    case payees
    case depositSources
    case bills
    case forecast
    case find
    case tags
    case business(PersistentIdentifier)
    case allBusinesses
    case taxPrep
    case purchases
}

struct PayeeJump: Identifiable {
    let id = UUID()
    let payee: PersistentIdentifier
    let account: PersistentIdentifier
    let accountName: String
    let entry: PersistentIdentifier
}

struct BankImportRequest: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// The last sidebar choice, saved by uuid so it survives relaunches and re-imports.
enum SidebarMemory {
    static let key = "sidebar.selection"

    static func encode(_ item: SidebarItem?, accounts: [Account], businesses: [Business]) -> String? {
        switch item {
        case .account(let id): accounts.first { $0.persistentModelID == id }.map { "account:\($0.uuid)" }
        case .business(let id): businesses.first { $0.persistentModelID == id }.map { "business:\($0.uuid)" }
        case .payees: "payees"
        case .depositSources: "depositSources"
        case .bills: "bills"
        case .forecast: "forecast"
        case .find: "find"
        case .tags: "tags"
        case .allBusinesses: "allBusinesses"
        case .taxPrep: "taxPrep"
        case .purchases: "purchases"
        case nil: nil
        }
    }

    static func decode(_ s: String, accounts: [Account], businesses: [Business]) -> SidebarItem? {
        let parts = s.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts[0] {
        case "account": return accounts.first { $0.uuid.uuidString == parts.last }.map { .account($0.persistentModelID) }
        case "business": return businesses.first { $0.uuid.uuidString == parts.last }.map { .business($0.persistentModelID) }
        case "payees": return .payees
        case "depositSources": return .depositSources
        case "bills": return .bills
        case "forecast": return .forecast
        case "find": return .find
        case "tags": return .tags
        case "allBusinesses": return .allBusinesses
        case "taxPrep": return .taxPrep
        case "purchases": return .purchases
        default: return nil
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    @Query(sort: \Account.name) private var accounts: [Account]
    @State private var selection: SidebarItem?
    @State private var showImport = false
    /// Bank import sheet, with any files dropped on the window.
    @State private var bankImport: BankImportRequest?
    @State private var showBackups = false
    @State private var showDataCheck = false
    @State private var restoreResult: String?
    @State private var restoreTarget: RestoreTarget?
    @State private var backupFailure: String?
    @State private var showClosed = false
    @State private var showInactiveBusinesses = false
    @State private var focusEntry: PersistentIdentifier?
    @Query(sort: \Business.name) private var businesses: [Business]
    @State private var editingAccount: Account?
    @State private var settingBalance: Account?
    /// Payees page opened from a register, and how to get back.
    @State private var payeeJump: PayeeJump?
    @State private var showNewAccount = false
    @State private var deletingAccount: Account?
    @State private var showNewBusiness = false
    /// Purchase to show when Purchases opens (from a register), and an Amazon export to import.
    @State private var purchaseJump: UUID?
    @State private var pendingAmazon: URL?
    @State private var taxPrepBusinessUUID: UUID?
    @State private var registerJumpFilter: (account: PersistentIdentifier, filter: BusinessReviewFilter, year: Int?)?
    @Query private var allPurchases: [Purchase]

    private var openAccounts: [Account] { accounts.filter { !$0.isClosed }.inSidebarOrder }
    private var closedAccounts: [Account] { accounts.filter { $0.isClosed }.inSidebarOrder }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Accounts") {
                    ForEach(openAccounts) { accountRow($0) }
                        .onMove { from, to in
                            openAccounts.arrange(fromOffsets: from, toOffset: to)
                            try? context.save()
                        }
                }
                if !closedAccounts.isEmpty {
                    Section(isExpanded: $showClosed) {
                        ForEach(closedAccounts) { accountRow($0) }
                            .onMove { from, to in
                                closedAccounts.arrange(fromOffsets: from, toOffset: to)
                                try? context.save()
                            }
                    } header: {
                        Text("Closed Accounts")
                    }
                }
                Section("Lists") {
                    Label("Find Transactions", systemImage: "magnifyingglass").tag(SidebarItem.find)
                    Label("Tags", systemImage: "tag").tag(SidebarItem.tags)
                    Label("Payees", systemImage: "person.2").tag(SidebarItem.payees)
                    Label("Deposit Sources", systemImage: "arrow.down.circle").tag(SidebarItem.depositSources)
                    Label("Bills & Deposits", systemImage: "calendar.badge.clock").tag(SidebarItem.bills)
                }
                Section("Planning") {
                    Label("Forecast", systemImage: "chart.xyaxis.line").tag(SidebarItem.forecast)
                }
                Section("Purchases") {
                    Label("All Purchases", systemImage: "shippingbox")
                        .badge(purchasesToReview)
                        .tag(SidebarItem.purchases)
                }
                Section("Business") {
                    ForEach(businesses.active) { b in
                        Label(b.name, systemImage: "briefcase").tag(SidebarItem.business(b.persistentModelID))
                    }
                    if !businesses.archived.isEmpty {
                        DisclosureGroup("Inactive Businesses", isExpanded: $showInactiveBusinesses) {
                            ForEach(businesses.archived) { b in
                                Label(b.name, systemImage: "briefcase")
                                    .foregroundStyle(.secondary)
                                    .tag(SidebarItem.business(b.persistentModelID))
                            }
                        }
                    }
                    if businesses.count > 1 {
                        Label("All Businesses", systemImage: "briefcase.circle").tag(SidebarItem.allBusinesses)
                    }
                    if !businesses.isEmpty {
                        Label("Tax Prep", systemImage: "checklist").tag(SidebarItem.taxPrep)
                    }
                    Button { showNewBusiness = true } label: { Label("Add Business…", systemImage: "plus") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            .toolbar {
                ToolbarItem {
                    Button { showNewAccount = true } label: { Label("New Account", systemImage: "plus") }
                        .help("Add an account")
                }
                ToolbarItem {
                    Button { showImport = true } label: { Label("Import from Money", systemImage: "square.and.arrow.down") }
                        .help("Import or re-import a Microsoft Money .mny file")
                }
            }
        } detail: {
            detail.onReceive(NotificationCenter.default.publisher(for: .demoScene)) { note in
                if let scene = note.object as? DemoScene { show(scene) }
            }
        }
        .sheet(isPresented: $showImport) { ImportView() }
        .sheet(isPresented: $showBackups) { BackupsView() }
        .sheet(item: $restoreTarget) { RestoreSheet(url: $0.url) }
        .alert("Automatic backup failed", isPresented: Binding(get: { backupFailure != nil }, set: { if !$0 { backupFailure = nil } })) {
            Button("Open Backups") { showBackups = true }
            Button("OK", role: .cancel) {}
        } message: { Text(backupFailure ?? "") }
        .sheet(isPresented: $showDataCheck) { DataCheckView() }
        .sheet(isPresented: $showNewAccount) {
            AccountEditor(account: nil) { selection = .account($0.persistentModelID) }
        }
        .sheet(item: $editingAccount) { AccountEditor(account: $0) }
        .sheet(item: $settingBalance) { SetBalanceView(account: $0) }
        .sheet(isPresented: $showNewBusiness) {
            BusinessEditor(business: nil) { selection = .business($0.persistentModelID) }
        }
        .confirmationDialog("Delete account?", isPresented: Binding(get: { deletingAccount != nil }, set: { if !$0 { deletingAccount = nil } }),
                            presenting: deletingAccount) { a in
            Button("Delete \(a.name) and its \((a.entries ?? []).count) transactions", role: .destructive) {
                if case .account(let id) = selection, id == a.persistentModelID { selection = nil }
                context.delete(a)
                try? context.save()
            }
        } message: { a in
            Text(a.moneyId != nil
                 ? "This account came from Money and will come back on the next re-import. Consider closing it instead."
                 : "This can't be undone. Closing the account keeps its history instead.")
        }
        .onReceive(NotificationCenter.default.publisher(for: .showMoneyImport)) { _ in showImport = true }
        .onReceive(NotificationCenter.default.publisher(for: .showBankImport)) { _ in bankImport = BankImportRequest(urls: []) }
        .sheet(item: $bankImport) { BankImportView(initialURLs: $0.urls, importAmazon: importAmazon) }
        .dropDestination(for: URL.self) { urls, _ in
            if let amazon = urls.first(where: AmazonExport.isExport) {
                importAmazon(amazon)
                return true
            }
            let bankTypes: Set<String> = ["csv", "xlsx", "xls", "ofx", "qfx", "qbo"]
            let usable = urls.filter { $0.hasDirectoryPath || bankTypes.contains($0.pathExtension.lowercased()) }
            guard !usable.isEmpty else { return false }
            bankImport = BankImportRequest(urls: usable)
            return true
        }
        .onReceive(NotificationCenter.default.publisher(for: .showFind)) { _ in selection = .find }
        .onReceive(NotificationCenter.default.publisher(for: .showBackups)) { _ in showBackups = true }
        .onReceive(NotificationCenter.default.publisher(for: .showDataCheck)) { _ in showDataCheck = true }
        .alert("Restore", isPresented: Binding(get: { restoreResult != nil }, set: { if !$0 { restoreResult = nil } })) {
            Button("OK") {}
        } message: { Text(restoreResult ?? "") }
        .task {
            if let msg = UserDefaults.standard.string(forKey: Backup.Key.lastRestoreResult) {
                UserDefaults.standard.removeObject(forKey: Backup.Key.lastRestoreResult)
                restoreResult = msg
            } else if let failure = UserDefaults.standard.string(forKey: Backup.Key.lastError) {
                backupFailure = failure
            }
        }
        .onAppear {
            if selection == nil, let saved = UserDefaults.standard.string(forKey: SidebarMemory.key) {
                selection = SidebarMemory.decode(saved, accounts: accounts, businesses: businesses)
            }
            if selection == nil, let first = openAccounts.first { selection = .account(first.persistentModelID) }
        }
        .onChange(of: selection) {
            // Leaving Payees ends the "came from a register" trip.
            if selection != .payees { payeeJump = nil }
            if selection != .purchases { purchaseJump = nil }
            if let s = SidebarMemory.encode(selection, accounts: accounts, businesses: businesses) {
                UserDefaults.standard.set(s, forKey: SidebarMemory.key)
            }
        }
    }

    @Query(sort: \AppSettings.created) private var settingsRecords: [AppSettings]
    private var purchasesToReview: Int {
        _ = index.version
        let from = settingsRecords.first?.reviewFrom ?? AppSettings.defaultReviewFrom
        return allPurchases.filter { PurchaseSettings.needsReview($0, from: from) }.count
    }

    /// Opens Purchases and imports an Amazon export dropped on the window or found among bank files.
    private func importAmazon(_ url: URL) {
        bankImport = nil
        selection = .purchases
        pendingAmazon = url
    }

    /// Screenshot tour (`--demo-tour`): goes to a screen and opens what the scene asks for.
    private func show(_ scene: DemoScene) {
        payeeJump = nil
        purchaseJump = nil
        focusEntry = nil
        bankImport = nil
        showBackups = false
        showDataCheck = false
        if let name = scene.account, let a = accounts.first(where: { $0.name == name }) {
            if let payee = scene.focusPayee {
                focusEntry = (a.entries ?? []).filter { $0.payee?.name == payee && $0.date <= Day.today }
                    .max { $0.date < $1.date }?.persistentModelID
            }
            selection = .account(a.persistentModelID)
        } else if let name = scene.business, let b = businesses.first(where: { $0.name == name }) {
            selection = .business(b.persistentModelID)
        } else {
            switch scene.page {
            case "payees": selection = .payees
            case "depositSources": selection = .depositSources
            case "bills": selection = .bills
            case "forecast": selection = .forecast
            case "find": selection = .find
            case "tags": selection = .tags
            case "taxPrep": selection = .taxPrep
            case "allBusinesses": selection = .allBusinesses
            case "purchases":
                purchaseJump = scene.purchaseVendor.flatMap { v in allPurchases.filter { $0.vendor == v }.max { $0.date < $1.date }?.uuid }
                selection = .purchases
            default: selection = nil
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            switch scene.sheet {
            case "bankImport": bankImport = BankImportRequest(urls: [DemoMode.downloadsFolder])
            case "backups": showBackups = true
            case "dataCheck": showDataCheck = true
            case "balance": NotificationCenter.default.post(name: .balanceAccount, object: nil)
            default: break
            }
        }
    }

    private func accountRow(_ a: Account) -> some View {
        AccountRow(account: a)
            .tag(SidebarItem.account(a.persistentModelID))
            .contextMenu {
                Button("Edit Account…") { editingAccount = a }
                Button("Set Balance…") { settingBalance = a }.disabled(a.isClosed)
                Button(a.isClosed ? "Reopen Account" : "Close Account") {
                    a.isClosed.toggle()
                    // Money refreshes a Money account's closed status on re-import; keep this choice.
                    if a.moneyId != nil { a.closedOverride = a.isClosed }
                    try? context.save()
                }
                Divider()
                Button("Delete Account…", role: .destructive) { deletingAccount = a }
            }
    }

    @ViewBuilder private var detail: some View {
        if accounts.isEmpty {
            WelcomeView(onImport: { showImport = true }, onRestore: { restoreTarget = RestoreTarget.choose() })
        } else {
            selectedDetail
        }
    }

    @ViewBuilder private var selectedDetail: some View {
        switch selection {
        case .account(let id):
            if let account = accounts.first(where: { $0.persistentModelID == id }) {
                let jump = registerJumpFilter?.account == id ? registerJumpFilter : nil
                RegisterView(account: account, focusEntry: $focusEntry,
                             initialReviewFilter: jump?.filter,
                             initialTaxYear: jump?.year,
                             open: { entryID, accountID in
                    registerJumpFilter = nil
                    focusEntry = entryID
                    selection = .account(accountID)
                }, showPayee: { payeeID, entryID in
                    payeeJump = PayeeJump(payee: payeeID, account: id, accountName: account.name, entry: entryID)
                    selection = .payees
                }, showPurchase: { purchaseID in
                    purchaseJump = purchaseID
                    selection = .purchases
                })
                .id("\(id)-\(jump?.filter.hashValue ?? 0)-\(jump?.year ?? 0)")
            }
        case .payees:
            PayeesView(initialPayee: payeeJump?.payee,
                       returnTo: payeeJump.map { j in (j.accountName, {
                           focusEntry = j.entry
                           selection = .account(j.account)
                       }) },
                       open: { entryID, accountID in
                           focusEntry = entryID
                           selection = .account(accountID)
                       })
                .id("payees-\(payeeJump?.id.uuidString ?? "")")
        case .depositSources:
            PayeesView(mode: .depositSources).id("deposits")
        case .bills:
            BillsView()
        case .forecast:
            ForecastView { entryID, accountID in
                focusEntry = entryID
                selection = .account(accountID)
            }
        case .find:
            FindView { entryID, accountID in
                focusEntry = entryID
                selection = .account(accountID)
            }
        case .tags:
            TagsView(openEntry: { entryID, accountID in
                focusEntry = entryID
                selection = .account(accountID)
            }, openPurchase: { purchaseID in
                purchaseJump = purchaseID
                selection = .purchases
            })
        case .business(let id):
            if let b = businesses.first(where: { $0.persistentModelID == id }) {
                BusinessView(business: b, open: { entryID, accountID in
                    registerJumpFilter = nil
                    focusEntry = entryID
                    selection = .account(accountID)
                }, openPurchase: { purchaseID in
                    purchaseJump = purchaseID
                    selection = .purchases
                }, openTaxPrep: { bizUUID in
                    taxPrepBusinessUUID = bizUUID
                    selection = .taxPrep
                }).id(id)
            }
        case .allBusinesses:
            AllBusinessesView()
        case .taxPrep:
            TaxPrepView(
                initialBusinessUUID: taxPrepBusinessUUID,
                openEntry: { entryID, accountID in
                    registerJumpFilter = nil
                    focusEntry = entryID
                    selection = .account(accountID)
                },
                openAccountFiltered: { accountID, filter, year in
                    registerJumpFilter = (accountID, filter, year)
                    selection = .account(accountID)
                },
                openPurchase: { purchaseID in
                    purchaseJump = purchaseID
                    selection = .purchases
                }
            )
            .id("taxPrep-\(taxPrepBusinessUUID?.uuidString ?? "all")")
        case .purchases:
            PurchasesView(open: { entryID, accountID in
                focusEntry = entryID
                selection = .account(accountID)
            }, initialPurchase: purchaseJump, importURL: $pendingAmazon)
            .id("purchases-\(purchaseJump?.uuidString ?? "")")
        case nil:
            if accounts.isEmpty {
                ContentUnavailableView {
                    Label("No data yet", systemImage: "banknote")
                } description: {
                    Text("Import your Microsoft Money file to bring in all of your history.")
                } actions: {
                    Button("Import from Money…") { showImport = true }.buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView("Select an account", systemImage: "building.columns")
            }
        }
    }
}

struct AccountRow: View {
    @Environment(LedgerIndex.self) private var index
    let account: Account

    private var balance: Int { index.totals[account.persistentModelID]?.current ?? account.openingBalanceCents }

    var body: some View {
        HStack {
            Label(account.name, systemImage: icon)
            if let b = account.business {
                Image(systemName: "briefcase.fill").font(.caption2).foregroundStyle(.secondary).help("Business account: \(b.name)")
            }
            Spacer()
            Text(Cents.string(balance))
                .monospacedDigit()
                .foregroundStyle(balance < 0 ? .red : .secondary)
                .font(.callout)
        }
    }

    private var icon: String {
        switch account.kind {
        case .bank: "building.columns"
        case .creditCard: "creditcard"
        case .loan: "doc.text"
        case .investment: "chart.line.uptrend.xyaxis"
        case .other: "folder"
        }
    }
}

extension Account {
    /// Balance including everything entered, future-dated entries too (Money's "Ending Balance").
    var currentBalanceCents: Int {
        openingBalanceCents + (entries ?? []).reduce(0) { $0 + $1.balanceEffectCents }
    }

    /// Balance as of a given day (inclusive).
    func balance(asOf day: Date) -> Int {
        openingBalanceCents + (entries ?? []).filter { $0.date <= day }.reduce(0) { $0 + $1.balanceEffectCents }
    }
}

/// Shown when there's no data yet (first launch, or a new Mac).
struct WelcomeView: View {
    let onImport: () -> Void
    let onRestore: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(nsImage: AppInfo.icon).resizable().interpolation(.high).frame(width: 140, height: 140)
            Text("Welcome to MacMoney").font(.largeTitle.bold())
            Text("Bring in your data to get started.").foregroundStyle(.secondary)
            HStack(spacing: 20) {
                choice("Import from Microsoft Money", icon: "square.and.arrow.down",
                       detail: "Start from your .mny file. Needs Java.", action: onImport)
                choice("Restore from Backup", icon: "clock.arrow.circlepath",
                       detail: "Moving to a new Mac? Choose a .macmoneybackup — from iCloud Drive, a USB drive, anywhere. Encrypted backups ask for their backup password.",
                       action: onRestore)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func choice(_ title: String, icon: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 30))
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(width: 260, height: 190)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
