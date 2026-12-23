import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Business use of the home for one tax year: the spaces, the home's bills, and both ways of
/// figuring Schedule C line 30.
struct HomeOfficeView: View {
    @Environment(\.modelContext) private var context
    @Environment(LedgerIndex.self) private var index
    let business: Business
    var open: (PersistentIdentifier, PersistentIdentifier) -> Void = { _, _ in }
    @Query(sort: \Tag.name) private var tags: [Tag]
    @State private var year = Day.year(of: Day.today) - (DemoTour.preset("business.lastYear") == nil ? 0 : 1)
    @State private var setup = HomeOfficeYear()
    /// The year `setup` was loaded for, so switching years never saves one year's details to another.
    @State private var loaded: Int?
    @State private var worksheet: HomeOfficeWorksheet?
    @State private var selection: Set<PersistentIdentifier> = []
    @State private var showGuide = DemoTour.preset("homeOffice.guide") != nil
    @State private var exporting = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Stepper("Tax year \(String(year))", value: $year, in: 1990...2100).monospacedDigit().fixedSize()
                if setup.isEmpty, let earlier = business.homeOfficeYear(before: year) {
                    Button("Copy \(String(earlier)) Setup") { copy(earlier) }
                        .help("Brings over the spaces, tag and bill types. The method and yearly amounts start over.")
                }
                Spacer(minLength: 0)
                Button { showGuide = true } label: { Label("About Home Office", systemImage: "questionmark.circle") }
                Button { exporting = true } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }
                    .disabled(worksheet == nil || setup.isEmpty)
            }
            .padding(12)
            Divider()
            HSplitView {
                HomeOfficeForm(setup: $setup, tags: tags, year: year)
                    .id("\(business.uuid)-\(loaded ?? 0)")
                    .frame(minWidth: 350, idealWidth: 390, maxWidth: 460, maxHeight: .infinity)
                results
                    .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear(perform: load)
        .onChange(of: year) { load() }
        .onChange(of: business.uuid) { load() }
        .onChange(of: setup) {
            guard loaded == year, business.homeOffice(year) != setup else { return }
            business.setHomeOffice(setup, year: year)
            try? context.save()
        }
        .task(id: "\(business.uuid)|\(index.version)|\(year)|\(setup.hashValue)") {
            // Wait for a pause in typing.
            if worksheet != nil { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            worksheet = ScheduleCReport(business: business, range: PeriodPicker.range(year: year, custom: false, from: Day.today, to: Day.today),
                                        context: context).homeOffice
        }
        .sheet(isPresented: $showGuide) { HomeOfficeGuide() }
        .fileExporter(isPresented: $exporting, document: CSVDocument(text: worksheet?.csv(business: business.name) ?? ""),
                      contentType: .commaSeparatedText, defaultFilename: "\(business.name) Home Office \(String(year))") { _ in }
    }

    private func load() {
        setup = business.homeOffice(year)
        loaded = year
        selection = []
    }

    private func copy(_ earlier: Int) {
        business.setHomeOffice(business.homeOffice(earlier).copiedForNewYear, year: year)
        try? context.save()
        loaded = nil   // reload the form's fields
        DispatchQueue.main.async { load() }
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        if let w = worksheet {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        card(w, .simplified, before: w.simplifiedBeforeLimit,
                             detail: "\(w.simplifiedSqFt) sq ft × $5" + (setup.officeSqFt > HomeOfficeWorksheet.simplifiedMaxSqFt ? " (300 is the most)" : ""),
                             note: "Uses no bills")
                        card(w, .regular, before: w.regular.beforeLimit,
                             detail: "\(HomeOfficeWorksheet.percent(setup.businessShare)) business share",
                             note: w.regular.carryOperating + w.regular.carryDepreciation > 0
                                ? "\(Cents.string(w.regular.carryOperating + w.regular.carryDepreciation)) carries to \(String(year + 1))" : "Shares the bills below")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Text("Limited to the profit before this deduction (line 29): **\(Cents.string(w.tentativeProfit))**")
                        .font(.callout).foregroundStyle(.secondary)
                    ForEach(w.reminders, id: \.self) { r in
                        Label(r, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                Divider()
                if w.groups.isEmpty {
                    ContentUnavailableView {
                        Label("No home bills yet", systemImage: "house")
                    } description: {
                        Text(setup.tagUUID == nil ? "Tag the home's bills, such as electric, water and HOA, then choose that tag on the left."
                                                  : "Nothing in \(String(year)) has this tag.")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView { groupList(w).padding(12) }
                        .frame(minHeight: 110, maxHeight: listHeight(w))
                    Divider()
                    billTable(w)
                }
            }
            .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func card(_ w: HomeOfficeWorksheet, _ method: HomeOfficeYear.Method, before: Int, detail: String, note: String) -> some View {
        let chosen = setup.method == method, allowed = w.allowed(method)
        return VStack(alignment: .leading, spacing: 4) {
            Text(method == .simplified ? "Simplified" : "Regular (Form 8829)").font(.headline)
            Text(Cents.string(allowed)).font(.title2.weight(.semibold)).monospacedDigit()
            Text(detail).font(.callout).foregroundStyle(.secondary)
            Text(allowed < before ? "\(Cents.string(before)) before the limit" : note).font(.callout)
                .foregroundStyle(allowed < before ? Color.orange : .secondary)
            if allowed < before && method == .regular { Text(note).font(.callout).foregroundStyle(.secondary) }
            Spacer(minLength: 4)
            if chosen {
                HStack {
                    Label("On line 30", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Button("Undo") { setup.method = .undecided }.buttonStyle(.link).help("Take it off line 30")
                }
            } else {
                Button("Use This Method") { setup.method = method }.disabled(setup.officeSqFt == 0)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.85)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(chosen ? Color.green : .clear, lineWidth: 1.5) }
    }

    /// Tall enough for every row, so the bills start right under the list.
    private func listHeight(_ w: HomeOfficeWorksheet) -> CGFloat {
        let withMenu = w.groups.filter { $0.count > 0 }.count
        return CGFloat(46 + 31 * withMenu + 23 * (w.groups.count - withMenu))
    }

    private func groupList(_ w: HomeOfficeWorksheet) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Home cost")
                Text("Type")
                Text("Office only").help("Tick a cost that was only for the business space, such as painting the office. All of it counts.")
                Text("Total").gridColumnAlignment(.trailing)
                Text("Business share").gridColumnAlignment(.trailing)
            }
            .font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(w.groups) { g in
                GridRow {
                    Text(g.count > 0 ? "\(g.shortName) (\(g.count))" : g.name).lineLimit(1)
                        .frame(minWidth: 90, maxWidth: .infinity, alignment: .leading).help(g.name)
                    if g.count > 0 {
                        Picker("Type", selection: Binding(get: { g.kind }, set: { setup.kinds[g.name] = $0 })) {
                            ForEach(HomeOfficeYear.Kind.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().frame(width: 150)
                        Toggle("Office only", isOn: Binding(get: { g.isDirect }, set: { on in
                            if on { setup.directGroups.insert(g.name) } else { setup.directGroups.remove(g.name) }
                        }))
                        .labelsHidden().toggleStyle(.checkbox).disabled(g.kind == .leaveOut)
                    } else {
                        Text(g.kind.title).foregroundStyle(.secondary)
                        Text("")
                    }
                    Text(Cents.string(g.cents)).monospacedDigit().fixedSize()
                    Text(g.kind == .leaveOut ? "—" : Cents.string(g.businessCents)).monospacedDigit().fixedSize()
                }
            }
        }
    }

    private func billTable(_ w: HomeOfficeWorksheet) -> some View {
        FastTable(rows: w.bills, columns: [
            FastColumn("Date", width: 84, min: 76, max: 110, monospaced: true, text: { Day.string($0.date) }).sorted { $0.date },
            FastColumn("Payee", width: 180, min: 80, text: { $0.payee }, style: { FastCellStyle(tooltip: $0.payee) }).sortedText { $0.payee },
            FastColumn("Home cost", width: 170, min: 70, text: { $0.group }, style: { FastCellStyle(dimmed: true, tooltip: $0.group) }).sortedText { $0.group },
            FastColumn("Account", width: 130, min: 60, text: { $0.account }, style: { FastCellStyle(dimmed: true, tooltip: $0.account) }).sortedText { $0.account },
            FastColumn("Amount", width: 92, min: 84, max: 130, align: .right, monospaced: true, text: { Cents.string($0.cents) })
                .sorted(by: { $0.cents }, descendingFirst: true),
        ], selection: $selection, autosave: "HomeOfficeBills", fitsWidth: true, defaultSort: ("Date", false),
        menu: { ids in
            guard ids.count == 1, let b = w.bills.first(where: { ids.contains($0.id) }), !b.isPurchaseItem else { return [] }
            return [.button("Show in Register") { showInRegister(b) }]
        }, onDoubleClick: showInRegister)
        .frame(minHeight: 120, maxHeight: .infinity)
    }

    private func showInRegister(_ bill: HomeOfficeWorksheet.Bill) {
        guard !bill.isPurchaseItem, let e = context.model(for: bill.id) as? Entry, let account = (e.splitParent ?? e).account else { return }
        open((e.splitParent ?? e).persistentModelID, account.persistentModelID)
    }
}

/// The year's details. Changes save as they're typed.
private struct HomeOfficeForm: View {
    @Binding var setup: HomeOfficeYear
    let tags: [Tag]
    let year: Int

    var body: some View {
        Form {
            Section {
                NumberField("Home, square feet", value: $setup.homeSqFt)
                    .help("The finished living area, including a finished basement. Leave out a garage unless you use it; add that below.")
                ForEach($setup.spaces) { $space in SpaceRow(space: $space) { setup.spaces.removeAll { $0.id == space.id } } }
                Button { setup.spaces.append(.init(name: setup.spaces.isEmpty ? "Office" : "")) } label: { Label("Add Space", systemImage: "plus") }
            } header: {
                Text("Space")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Count only areas used regularly and only for the business.")
                    if setup.homeSqFt > 0 {
                        Text("\(setup.officeSqFt.formatted()) of \(setup.totalSqFt.formatted()) sq ft = \(HomeOfficeWorksheet.percent(setup.businessShare))").monospacedDigit()
                    }
                }
                .foregroundStyle(.secondary)
            }
            Section("Home bills") {
                Picker("Tag", selection: $setup.tagUUID) {
                    Text("None").tag(UUID?.none)
                    ForEach(tags) { Text($0.name).tag(Optional($0.uuid)) }
                }
                .help("Every \(String(year)) transaction with this tag is treated as a cost of the home. Leave them personal; they don't need a business or a tax line.")
            }
            Section {
                AmountField("Mortgage interest", cents: $setup.mortgageInterestCents).help("From Form 1098. Not the mortgage payments, which are mostly principal.")
                AmountField("Property tax", cents: $setup.realEstateTaxCents).help("Leave blank if the tax bills have the tag.")
                AmountField("Home insurance", cents: $setup.insuranceCents).help("Leave blank if the insurance bills have the tag.")
                AmountField("Depreciation, business share", cents: $setup.depreciationCents).help("Form 8829, line 42, from your accountant.")
                Toggle("We itemize deductions", isOn: $setup.itemizes)
                    .help("On when interest and property tax are on Schedule A. Then their business share is deducted even in a loss.")
            } header: {
                Text("Yearly amounts for the whole home")
            } footer: {
                Text("Only the regular method uses these.").foregroundStyle(.secondary)
            }
            Section("Carried from \(String(year - 1))") {
                AmountField("Operating expenses", cents: $setup.carriedOperatingCents).help("Last Form 8829, line 43.")
                AmountField("Depreciation", cents: $setup.carriedDepreciationCents).help("Last Form 8829, line 44.")
            }
        }
        .formStyle(.grouped)
    }
}

private struct SpaceRow: View {
    @Binding var space: HomeOfficeYear.Space
    let remove: () -> Void
    @State private var isSeparate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle("Count it", isOn: $space.isIncluded).labelsHidden().toggleStyle(.checkbox).help("Untick to keep it here without counting it")
                TextField("Name", text: $space.name, prompt: Text("Office, studio, storage")).labelsHidden()
                NumberField("Square feet", value: $space.sqFt).labelsHidden().frame(width: 70)
                Text("sq ft").foregroundStyle(.secondary)
                Button(action: remove) { Image(systemName: "minus.circle") }.buttonStyle(.plain).foregroundStyle(.secondary).help("Remove this space")
            }
            Toggle("In a garage or building not in the home's square feet", isOn: $isSeparate)
                .toggleStyle(.checkbox).font(.callout)
                .onChange(of: isSeparate) { if !isSeparate { space.addedSqFt = 0 } }
            if isSeparate {
                HStack {
                    Text("Whole garage or building").font(.callout)
                    Spacer()
                    NumberField("Whole area", value: $space.addedSqFt).labelsHidden().frame(width: 70)
                    Text("sq ft").foregroundStyle(.secondary)
                }
                .help("Its full size is added to the home's total, so the business share is figured on the same places.")
            }
        }
        .opacity(space.isIncluded ? 1 : 0.6)
        .onAppear { isSeparate = space.addedSqFt > 0 }
    }
}

/// A whole number that saves as it's typed.
private struct NumberField: View {
    let title: String
    @Binding var value: Int
    @State private var text = ""

    init(_ title: String, value: Binding<Int>) { (self.title, _value) = (title, value) }

    var body: some View {
        TextField(title, text: $text, prompt: Text("0")).multilineTextAlignment(.trailing).monospacedDigit()
            .onAppear { text = value == 0 ? "" : String(value) }
            .onChange(of: text) { value = min(1_000_000, Int(text.filter(\.isNumber)) ?? 0) }
    }
}

private struct AmountField: View {
    let title: String
    @Binding var cents: Int
    @State private var text = ""

    init(_ title: String, cents: Binding<Int>) { (self.title, _cents) = (title, cents) }

    var body: some View {
        TextField(title, text: $text, prompt: Text("0.00")).monospacedDigit()
            .onAppear { text = cents == 0 ? "" : Cents.plain(cents) }
            .onChange(of: text) { cents = max(0, Cents.parse(text) ?? 0) }
    }
}

/// The short version of docs/home-office.md.
struct HomeOfficeGuide: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Home Office").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GuideSection("What counts as business space", [
                        "An area used **regularly and only** for the business. A room that's also a guest room doesn't count.",
                        "It generally has to be your main place of business, which includes where you do the books and scheduling if you have no other office.",
                        "Add each area separately: office, practice studio, storage. Ask your accountant about storage of your own equipment.",
                        "**Garage or outbuilding:** if the home's square feet leave it out, tick the box and enter its whole size, even if you use half.",
                    ])
                    GuideSection("Choose a method each year", [
                        "**Simplified:** $5 per square foot, up to 300 square feet ($1,500). No bills needed, and nothing carries forward.",
                        "**Regular (Form 8829):** the business share of the home's costs. Costs over the limit carry to next year.",
                        "Interest and property tax may already be deducted on Schedule A, so a higher regular amount isn't always more saved.",
                    ])
                    GuideSection("The home's bills", [
                        "Give electric, water, gas, HOA and similar bills one tag, and choose it here. A **payee rule** can add it for you.",
                        "Leave them **personal**, at 100%. Don't put them on Utilities (line 25); the business share is figured here.",
                        "**Office only:** for work on the business space itself, such as painting the office. All of it counts.",
                        "Improvements, such as a remodel, are usually depreciated. Set them to **Leave out** and ask your accountant.",
                        "Mortgage payments are left out. Enter the interest from Form 1098.",
                    ])
                    GuideSection("The limit", [
                        "The deduction can't be more than the business's profit before it (line 29).",
                        "If part of the income is earned away from home, such as at events, the limit can be lower. Your accountant works that out.",
                        "If two businesses share the space, count each area for only one.",
                    ])
                    Text("This is general help, not tax advice. Your accountant has the final say.").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 12)
            }
            HStack {
                Link("Full guide", destination: HelpGuide.homeOffice.url)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 600)
    }
}
