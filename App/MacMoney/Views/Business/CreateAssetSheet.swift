import SwiftUI
import SwiftData

/// What to open `CreateAssetSheet` with.
struct AssetRequest: Identifiable {
    let id = UUID()
    let business: Business
    let purchases: [AssetPurchase]
    let selected: Set<UUID>
}

/// Makes an asset from one or more purchases, or links them to one already in the list.
struct CreateAssetSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allAssets: [Asset]
    let request: AssetRequest

    @State private var selected: Set<UUID> = []
    @State private var target: UUID?
    @State private var addCost = false
    @State private var name = ""
    @State private var suggestedName = ""
    @State private var placed = Day.today
    @State private var suggestedDate = Day.today
    @State private var firstYear: FirstYearDepreciation = .later
    @State private var done: String?

    private var assets: [Asset] { allAssets.filter { $0.businessUUID == request.business.uuid } }
    private var chosen: [AssetPurchase] { request.purchases.filter { selected.contains($0.id) } }
    private var cost: Int { chosen.reduce(0) { $0 + $1.cents } }

    var body: some View {
        let statuses = AssetPurchase.statuses(request.purchases, assets: assets)
        VStack(alignment: .leading, spacing: 12) {
            Text("Create Asset").font(.title2.bold())
            Text("Tick the payments for one item, such as a deposit and its balance. Create a separate asset for each item.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(request.purchases) { p in
                        row(p, statuses[p.id] ?? .missing)
                        Divider()
                    }
                }
            }
            .frame(height: min(190, CGFloat(request.purchases.count) * 40 + 4))
            Form {
                Picker("Asset", selection: $target) {
                    Text("New asset").tag(UUID?.none)
                    if !assets.isEmpty {
                        Divider()
                        ForEach(assets.sorted { $0.name < $1.name }) { Text($0.name).tag(Optional($0.uuid)) }
                    }
                }
                .help("Choose an asset that's already in the list to link these purchases to it.")
                if target == nil {
                    TextField("Description", text: $name)
                    DatePicker("Placed in service", selection: Binding(get: { Day.toLocal(placed) }, set: { placed = Day.normalize($0) }), displayedComponents: .date)
                        .help("The day it was ready to use in the business, which can be later than the day you paid.")
                    LabeledContent("Cost") { Text(Cents.string(cost)).monospacedDigit() }
                    Picker("Estimate for \(String(Day.year(of: placed)))", selection: $firstYear) {
                        ForEach(FirstYearDepreciation.allCases) { Text($0.title).tag($0) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        if let c = firstYear.cents(cost: max(0, cost)) {
                            Text("\(Cents.string(c)) on line 13, marked as an estimate until you enter the filed amount.").foregroundStyle(.primary)
                        }
                        Text(firstYear.hint)
                        if firstYear == .fiveYear || firstYear == .sevenYear,
                           FirstYearDepreciation.isMidQuarter(assets: assets, adding: cost, placed: placed) {
                            Label("Over 40% of this year's equipment was placed in service after September, so mid-quarter rates may apply instead. Ask your accountant.",
                                  systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                        if cost > 0 && cost <= 2_500_00 {
                            Text("Items of $2,500 or less can often be deducted in full as an expense instead, if your return makes that election. Ask your accountant.")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    Toggle("Add \(Cents.string(cost)) to its cost", isOn: $addCost)
                        .help("Turn on for a further payment. Leave off if the asset's cost already includes this.")
                }
            }
            .formStyle(.grouped)
            if chosen.contains(where: { !$0.isEquipment }) {
                Label("These will move to Equipment / asset purchase, so the cost isn't deducted twice.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if let done { Label(done, systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout).lineLimit(1) }
                Spacer()
                Button(done == nil ? "Cancel" : "Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(target == nil ? "Create Asset" : "Link to Asset") { save() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(chosen.isEmpty || (target == nil && (cost <= 0 || name.nilIfBlank == nil)))
            }
        }
        .padding(20)
        .frame(width: 600, height: 640)
        .onAppear {
            selected = request.selected
            if DemoTour.preset("assets.create") != nil { firstYear = .sevenYear }
            suggest()
        }
        .onChange(of: selected) { suggest() }
    }

    private func row(_ p: AssetPurchase, _ status: AssetPurchase.Status) -> some View {
        HStack(spacing: 10) {
            let linked = if case .linked = status { true } else { false }
            Toggle("", isOn: Binding(get: { selected.contains(p.id) }, set: { if $0 { selected.insert(p.id) } else { selected.remove(p.id) } }))
                .toggleStyle(.checkbox).labelsHidden().disabled(linked)
                .accessibilityLabel("\(p.payee) \(Cents.string(p.cents))")
            Text(Day.string(p.date)).monospacedDigit().frame(width: 72, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(p.payee.nilIfBlank ?? p.title).lineLimit(1)
                switch status {
                case .linked(let a): Text("In Assets as “\(a.name)”").font(.caption).foregroundStyle(.green).lineLimit(1)
                case .looksLike(let a): Text("Looks like “\(a.name)”").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                case .missing: if let d = p.detail.nilIfBlank { Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            Spacer()
            if case .looksLike(let a) = status {
                Button("Link") {
                    AssetPurchase.link([p], to: a, business: request.business, addingCost: false, in: context)
                    selected.remove(p.id)
                    done = "Linked to “\(a.name)”"
                }
                .controlSize(.small).help("It's the same item. The asset doesn't change.")
            }
            Text(Cents.string(p.cents)).monospacedDigit()
        }
        .frame(height: 39)
        .foregroundStyle(p.cents < 0 ? .secondary : .primary)
    }

    /// Fills in the name and date from the ticked purchases, unless they've been typed over.
    private func suggest() {
        let largest = chosen.max { $0.cents < $1.cents }?.title ?? ""
        if name == suggestedName { name = largest }
        suggestedName = largest
        let latest = chosen.map(\.date).max() ?? Day.today
        if placed == suggestedDate { placed = latest }
        suggestedDate = latest
    }

    private func save() {
        let asset: Asset
        if let target {
            guard let a = assets.first(where: { $0.uuid == target }) else { return }
            asset = a
        } else {
            asset = Asset(name: name.trimmingCharacters(in: .whitespaces))
            asset.businessUUID = request.business.uuid
            asset.placedInService = placed
            asset.method = firstYear.method
            if let c = firstYear.cents(cost: cost) {
                asset.yearAmounts = [Day.year(of: placed): c]
                asset.estimatedYears = [Day.year(of: placed)]
            }
            context.insert(asset)
        }
        AssetPurchase.link(chosen, to: asset, business: request.business, addingCost: target == nil || addCost, in: context)
        let statuses = AssetPurchase.statuses(request.purchases, assets: assets.filter { $0.uuid != asset.uuid } + [asset])
        let left = request.purchases.contains { p in if case .missing = statuses[p.id], p.cents > 0 { true } else { false } }
        if !left { dismiss(); return }
        done = target == nil ? "Created “\(asset.name)”" : "Linked to “\(asset.name)”"
        (selected, target, addCost, firstYear) = ([], nil, false, .later)
        name = ""
        suggestedName = ""
        placed = suggestedDate
    }
}

extension CreateAssetSheet {
    /// The right-click command, ticking what's already equipment, or everything when nothing is.
    static func menuItem(_ entries: [Entry], business: Business, in context: ModelContext, open: @escaping (AssetRequest) -> Void) -> FastMenuItem {
        .button("Create Asset…") {
            let found = AssetPurchase.from(entries, business: business, in: context)
            let statuses = AssetPurchase.statuses(found, assets: Asset.all(for: business, in: context))
            let free = found.filter { p in if case .missing = statuses[p.id] { true } else { false } }
            let equipment = free.filter(\.isEquipment)
            open(AssetRequest(business: business, purchases: found, selected: Set((equipment.isEmpty ? free : equipment).map(\.id))))
        }
    }
}

/// Says that equipment purchases have no asset yet, and offers to make them.
struct MissingAssetsBanner: View {
    let missing: [AssetPurchase]
    let action: () -> Void

    var body: some View {
        HStack {
            Label("\(missing.count) equipment purchase\(missing.count == 1 ? " isn't" : "s aren't") in Assets yet (\(Cents.string(missing.reduce(0) { $0 + $1.cents }))), so no depreciation is counted for \(missing.count == 1 ? "it" : "them").",
                  systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(missing.count == 1 ? "Create Asset…" : "Create Assets…", action: action)
        }
    }
}
