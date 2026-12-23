import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// A business's depreciable assets and each year's depreciation, entered from the accountant's
/// depreciation schedule. The year's amounts go on Schedule C line 13.
struct AssetsView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    let business: Business
    @Query private var allAssets: [Asset]
    @State private var selection: Set<PersistentIdentifier> = []
    @State private var show: Show = DemoTour.preset("assets.show").flatMap(Show.init(rawValue:)) ?? .all
    @State private var search = DemoTour.preset("assets.search") ?? ""
    /// Bumped after an import so the open form reloads the amounts it shows.
    @State private var imports = 0
    @State private var year = Day.year(of: Day.today) - (DemoTour.preset("business.lastYear") == nil ? 0 : 1)
    @State private var deleting: Asset?
    @State private var picking = false
    @State private var savingTemplate = false
    @State private var plan: PlanBox?
    @State private var message: String?
    @State private var equipment: [AssetPurchase] = []
    @State private var missing: [AssetPurchase] = []
    @State private var assetRequest: AssetRequest?

    private struct PlanBox: Identifiable {
        let id = UUID()
        let plan: AssetImport
    }

    private var assets: [Asset] {
        allAssets.filter { $0.businessUUID == business.uuid }
            .sorted { ($0.placedInService ?? .distantPast, $0.name) < ($1.placedInService ?? .distantPast, $1.name) }
    }

    private enum Show: String, CaseIterable, Identifiable {
        case all = "All Assets", inUse = "In Use", retired = "Retired", overCost = "Over Cost"
        var id: String { rawValue }

        func includes(_ r: AssetRow) -> Bool {
            switch self {
            case .all: true
            case .inUse: r.disposed == nil
            case .retired: r.disposed != nil
            case .overCost: r.remaining < 0
            }
        }
    }

    private func shown(_ rows: [AssetRow]) -> [AssetRow] {
        let words = search.split(separator: " ")
        return rows.filter { r in
            show.includes(r) && words.allSatisfy { "\(r.name) \(r.method) \(r.notes)".localizedCaseInsensitiveContains($0) }
        }
    }

    var body: some View {
        let assets = assets
        let rows = assets.map { AssetRow($0, year: year) }
        HSplitView {
            VStack(spacing: 0) {
                controls
                summary(rows)
                if !missing.isEmpty {
                    MissingAssetsBanner(missing: missing) { createAssets() }
                        .font(.callout).padding(.horizontal, 12).padding(.bottom, 12)
                }
                Divider()
                if assets.isEmpty {
                    ContentUnavailableView {
                        Label("No assets yet", systemImage: "shippingbox")
                    } description: {
                        Text("List the equipment, computers and furniture this business depreciates, with each year's amount from your accountant's depreciation schedule.")
                    } actions: {
                        Button("Add Asset") { add() }
                        Button("Import from CSV…") { picking = true }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let visible = shown(rows)
                    table(visible)
                        .overlay {
                            if visible.isEmpty {
                                ContentUnavailableView("No matching assets", systemImage: "magnifyingglass",
                                                       description: Text("Change the search or choose All Assets."))
                            }
                        }
                }
                Divider()
                Text("Enter each year's amount from your accountant's depreciation schedule. MacMoney only estimates the first year of new purchases.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 8)
            }
            .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)
            if !assets.isEmpty {
                Group {
                    if let a = assets.first(where: { selection.contains($0.persistentModelID) }) {
                        AssetDetail(asset: a).id("\(a.uuid)-\(imports)")
                    } else {
                        ContentUnavailableView("Select an asset", systemImage: "shippingbox",
                                               description: Text("Its cost, yearly depreciation and notes appear here."))
                    }
                }
                .frame(minWidth: 340, idealWidth: 380, maxWidth: 440, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                plan = PlanBox(plan: AssetImport(csv: String(decoding: try Data(contentsOf: url), as: UTF8.self)))
            } catch { message = error.localizedDescription }
        }
        .task(id: "\(business.uuid)|\(index.version)|\(year)") {
            let report = ScheduleCReport(business: business, range: Day.date(year: year, month: 1, day: 1)...Day.date(year: year, month: 12, day: 31), context: context)
            (equipment, missing) = (report.equipment, report.missingAssets)
            if DemoTour.preset("assets.create") != nil {
                equipment = DemoTour.samplePurchases(model: business.persistentModelID)
                missing = equipment
                if DemoTour.preset("assets.create") == "sheet", assetRequest == nil {
                    assetRequest = AssetRequest(business: business, purchases: equipment, selected: Set(equipment.prefix(2).map(\.id)))
                }
            }
        }
        .sheet(item: $assetRequest) { CreateAssetSheet(request: $0) }
        .sheet(item: $plan) { box in
            AssetImportSheet(business: business, plan: box.plan, existing: assets) { summary in
                imports += 1
                message = summary
            }
        }
        .alert("Import Assets", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: { Text(message ?? "") }
        .onAppear {
            if selection.isEmpty, let first = assets.first { selection = [first.persistentModelID] }
            if DemoTour.preset("assets.import") != nil { plan = PlanBox(plan: AssetImport(csv: AssetImport.template)) }
        }
        .confirmationDialog("Delete asset?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { a in
            Button("Delete \(a.name)", role: .destructive) {
                context.delete(a)
                try? context.save()
            }
        } message: { _ in
            Text("Its depreciation comes off Schedule C for every year. If it was sold or scrapped, set a disposed date instead.")
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Stepper("Tax year \(String(year))", value: $year, in: 1990...2100).monospacedDigit().fixedSize()
            Picker("Show", selection: $show) { ForEach(Show.allCases) { Text($0.rawValue).tag($0) } }
                .labelsHidden().fixedSize().help("Which assets to list")
            TextField("Search assets", text: $search)
                .textFieldStyle(.roundedBorder).frame(minWidth: 90, maxWidth: 240)
            Spacer(minLength: 0)
            Button { add() } label: { Label("Add Asset", systemImage: "plus") }.fixedSize()
            Menu {
                Button("Import from CSV…") { picking = true }
                Button("Save CSV Template…") { savingTemplate = true }
            } label: { Label("Import", systemImage: "square.and.arrow.down") }
            .fixedSize()
            .fileExporter(isPresented: $savingTemplate, document: CSVDocument(text: AssetImport.template),
                          contentType: .commaSeparatedText, defaultFilename: "MacMoney assets template") { _ in }
        }
        .padding(.horizontal, 12).padding(.top, 12)
    }

    /// Totals for the whole business, whatever the list is filtered to.
    private func summary(_ rows: [AssetRow]) -> some View {
        let retired = rows.filter { $0.disposed != nil }.count
        let over = rows.filter { $0.remaining < 0 }.count
        let estimated = rows.contains { $0.estimated && $0.amount != 0 }
        return HStack(alignment: .top, spacing: 28) {
            figure("Line 13 for \(String(year))", rows.reduce(0) { $0 + $1.amount },
                   note: estimated ? "includes estimates" : nil, color: .orange)
            figure("Total cost", rows.reduce(0) { $0 + $1.cost },
                   note: "\(rows.count) asset\(rows.count == 1 ? "" : "s")" + (retired > 0 ? ", \(retired) retired" : ""))
            figure("Depreciated through \(String(year))", rows.reduce(0) { $0 + $1.depreciated },
                   note: over > 0 ? "\(over) over cost" : nil, color: .red)
            figure("Left to depreciate", rows.reduce(0) { $0 + max(0, $1.remaining) })
                .help("What remains of each asset's cost. Assets depreciated beyond their cost count as zero.")
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private func figure(_ title: String, _ cents: Int, note: String? = nil, color: Color = .secondary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(Cents.string(cents)).font(.title3.weight(.semibold)).monospacedDigit()
            Text(note ?? " ").font(.caption).foregroundStyle(color)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func table(_ rows: [AssetRow]) -> some View {
        FastTable(rows: rows, columns: [
            FastColumn("Asset", width: 210, min: 110, max: 520, text: { $0.disposed == nil ? $0.name : "\($0.name) (retired)" },
                       style: { r in
                           FastCellStyle(dimmed: r.disposed != nil,
                                         tooltip: [r.name, r.disposed.map { "Retired \(Day.string($0))" }, r.notes.isEmpty ? nil : r.notes]
                                             .compactMap { $0 }.joined(separator: "\n"))
                       })
                .sortedText { $0.name },
            FastColumn("In Service", width: 100, min: 76, max: 110, monospaced: true, text: { Day.string($0.placed) })
                .sorted { $0.placed ?? .distantPast },
            FastColumn("Method", width: 110, min: 44, text: { $0.method }, style: { FastCellStyle(dimmed: true, tooltip: $0.method) })
                .sortedText { $0.method },
            money("Cost") { $0.cost },
            money(String(year), id: "Year", help: "Depreciation for the tax year. An asterisk marks an estimate.",
                  text: { Cents.string($0.amount) + ($0.estimated && $0.amount != 0 ? "*" : "") },
                  style: { FastCellStyle(dimmed: $0.amount == 0, tooltip: $0.estimated && $0.amount != 0 ? "Estimate" : nil) }) { $0.amount },
            money("Depreciated", help: "Total through the tax year") { $0.depreciated },
            money("Remaining", help: "Cost less depreciation through the tax year",
                  style: { $0.remaining < 0 ? FastCellStyle(color: .systemRed, tooltip: "Depreciated beyond its cost") : FastCellStyle(dimmed: $0.remaining == 0) }) { $0.remaining },
        ], selection: $selection, multipleSelection: false, autosave: "AssetList", fitsWidth: true, defaultSort: ("In Service", true),
        menu: { ids in [.button("Delete Asset…") { askToDelete(ids) }] },
        onDelete: { askToDelete($0) })
    }

    private func money(_ title: String, id: String? = nil, help: String? = nil, text: ((AssetRow) -> String)? = nil,
                       style: ((AssetRow) -> FastCellStyle)? = nil, value: @escaping (AssetRow) -> Int) -> FastColumn<AssetRow> {
        FastColumn(title, id: id, width: 92, min: 84, max: 130, align: .right, monospaced: true, help: help,
                   text: text ?? { Cents.string(value($0)) }, style: style)
            .sorted(by: value, descendingFirst: true)
    }

    private func askToDelete(_ ids: Set<PersistentIdentifier>) {
        deleting = assets.first { ids.contains($0.persistentModelID) }
    }

    private func createAssets() {
        assetRequest = AssetRequest(business: business, purchases: equipment, selected: Set(missing.prefix(1).map(\.id)))
    }

    private func add() {
        let a = Asset(name: "New asset")
        a.businessUUID = business.uuid
        a.placedInService = Day.today
        context.insert(a)
        try? context.save()
        show = .all   // so the new asset is in the list
        search = ""
        selection = [a.persistentModelID]
    }
}

/// One line of the asset list, worked out for the chosen tax year.
private struct AssetRow: Identifiable {
    let id: PersistentIdentifier
    let name: String, method: String, notes: String
    let placed: Date?, disposed: Date?
    let cost: Int, amount: Int, depreciated: Int, remaining: Int
    let estimated: Bool

    init(_ a: Asset, year: Int) {
        id = a.persistentModelID
        (name, method, notes) = (a.name, a.method, a.notes)
        (placed, disposed) = (a.placedInService, a.disposedDate)
        cost = a.costCents
        amount = a.yearAmounts[year] ?? 0
        depreciated = a.depreciatedCents(through: year)
        remaining = a.remainingCents(through: year)
        estimated = a.estimatedYears.contains(year)
    }
}

private struct AssetDetail: View {
    @Environment(\.modelContext) private var context
    @Bindable var asset: Asset
    @State private var cost = ""
    @State private var prior = ""
    @State private var years: [YearRow] = []
    @State private var purchases: [Source] = []

    /// A purchase the asset is linked to.
    struct Source: Identifiable {
        let id: UUID
        let title: String
    }

    struct YearRow: Identifiable {
        let id = UUID()
        var year: Int
        var amount: String
        var estimated = false
    }

    var body: some View {
        Form {
            Section("Asset") {
                TextField("Description", text: $asset.name)
                DatePicker("Placed in service", selection: Binding(get: { Day.toLocal(asset.placedInService ?? Day.today) },
                                                                  set: { asset.placedInService = Day.normalize($0) }), displayedComponents: .date)
                TextField("Cost or basis", text: $cost, prompt: Text("0.00"))
                    .help("The full cost on the depreciation schedule, before any Section 179 or bonus.")
                    .onChange(of: cost) { asset.costCents = Cents.parse(cost) ?? 0 }
                TextField("Method", text: $asset.method, prompt: Text("As on the schedule, e.g. 5-yr MACRS, Section 179"))
            }
            Section {
                TextField("Before the years below", text: $prior, prompt: Text("0.00"))
                    .onChange(of: prior) { asset.priorDepreciationCents = Cents.parse(prior) ?? 0 }
                    .help("Depreciation already taken in earlier years, as one figure, if you aren't entering those years one by one.")
                ForEach($years) { $row in
                    HStack {
                        TextField("Year", value: $row.year, format: .number.grouping(.never)).frame(width: 70).labelsHidden()
                        TextField("Amount", text: $row.amount, prompt: Text("0.00")).labelsHidden().multilineTextAlignment(.trailing)
                        Toggle("Estimate", isOn: $row.estimated).toggleStyle(.checkbox)
                            .help("A projection, not yet the amount on the filed schedule")
                        Button { years.removeAll { $0.id == row.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove this year")
                    }
                }
                Button { years.append(YearRow(year: (years.map(\.year).max() ?? Day.year(of: Day.today) - 1) + 1, amount: "")) } label: {
                    Label("Add Year", systemImage: "plus")
                }
            } header: {
                Text("Depreciation by tax year")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    LabeledContent("Depreciated so far") { Text(Cents.string(asset.depreciatedCents())).monospacedDigit() }
                    LabeledContent("Remaining") {
                        Text(Cents.string(asset.remainingCents())).monospacedDigit().foregroundStyle(asset.remainingCents() < 0 ? .red : .primary)
                    }
                    if asset.remainingCents() < 0 {
                        Label("More has been depreciated than the asset cost. Check the amounts against the schedule.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.callout)
            }
            if !purchases.isEmpty {
                Section("Purchases") {
                    ForEach(purchases) { p in
                        HStack {
                            Text(p.title).lineLimit(1)
                            Spacer()
                            Button("Unlink") {
                                asset.sources.remove(p.id)
                                purchases.removeAll { $0.id == p.id }
                                try? context.save()
                            }
                            .controlSize(.small)
                            .help("The purchase stays, and shows as not in Assets. The asset's cost doesn't change.")
                        }
                    }
                }
            }
            Section("Disposal and notes") {
                Toggle("Sold, scrapped or no longer used", isOn: Binding(get: { asset.disposedDate != nil },
                                                                        set: { asset.disposedDate = $0 ? Day.today : nil }))
                    .help("For gear that's gone or given up for good. Leave it off for gear that's only idle: it usually keeps depreciating. Past depreciation stays as it was filed.")
                if asset.disposedDate != nil {
                    DatePicker("Date", selection: Binding(get: { Day.toLocal(asset.disposedDate ?? Day.today) },
                                                          set: { asset.disposedDate = Day.normalize($0) }), displayedComponents: .date)
                }
                TextField("Notes", text: $asset.notes, axis: .vertical).lineLimit(2...5)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            cost = asset.costCents == 0 ? "" : Cents.plain(asset.costCents)
            prior = asset.priorDepreciationCents == 0 ? "" : Cents.plain(asset.priorDepreciationCents)
            years = asset.yearAmounts.sorted { $0.key < $1.key }.map { YearRow(year: $0.key, amount: Cents.plain($0.value), estimated: asset.estimatedYears.contains($0.key)) }
        }
        .task(id: asset.sourceUUIDs) { purchases = sources() }
        .onChange(of: years.map { "\($0.year)=\($0.amount)=\($0.estimated)" }) {
            var amounts: [Int: Int] = [:]
            for row in years { if let c = Cents.parse(row.amount), c != 0 { amounts[row.year, default: 0] += abs(c) } }
            asset.yearAmounts = amounts
            asset.estimatedYears = Set(years.filter { $0.estimated && amounts[$0.year] != nil }.map(\.year))
            try? context.save()
        }
        .onDisappear { try? context.save() }
    }

    private func sources() -> [Source] {
        asset.sources.compactMap { id -> (Date, Source)? in
            if let e = try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.uuid == id })).first {
                let payee = (e.splitParent ?? e).payee?.name ?? "Transaction"
                return (e.date, Source(id: id, title: "\(Day.string(e.date))  \(payee)  \(Cents.string(abs(e.amountCents)))"))
            }
            if let i = try? context.fetch(FetchDescriptor<PurchaseItem>(predicate: #Predicate { $0.uuid == id })).first {
                return (i.purchase?.chargeDate ?? i.created, Source(id: id, title: "\(i.shortName)  \(Cents.string(i.amountCents))"))
            }
            return nil
        }
        .sorted { $0.0 < $1.0 }.map(\.1)
    }
}
