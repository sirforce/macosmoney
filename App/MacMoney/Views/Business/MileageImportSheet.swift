import SwiftUI
import SwiftData

/// Preview of a MileIQ report before anything is saved: which vehicle each drive goes to, the
/// totals to compare with MileIQ, and what's new or changed since the last import.
struct MileageImportSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let business: Business
    let plan: MileageImport
    var onDone: (String) -> Void

    @State private var targets: [String: MileageImport.Target] = [:]
    @State private var removeMissing = false
    @State private var selection: Set<Int> = []
    @State private var error: String?
    /// Worked out once, so choosing a vehicle doesn't read every trip again.
    @State private var imported: [String: MileageEntry] = [:]
    @State private var rates: MileageRates?

    private var vehicles: [Vehicle] { (business.vehicles ?? []).sorted { $0.name < $1.name } }
    private var included: [MileageImport.Row] { plan.rows.filter { (targets[$0.vehicle] ?? .skip) != .skip } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Import MileIQ Drives into \(business.name)").font(.title2.bold())
                if plan.problems.isEmpty, let days = plan.days {
                    Text("\(plan.rows.count) drives, \(Day.string(days.lowerBound)) to \(Day.string(days.upperBound))").foregroundStyle(.secondary)
                }
            }
            if !plan.problems.isEmpty {
                Label("Nothing has been imported.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                List(Array(plan.problems.enumerated()), id: \.offset) { Text($0.element) }
            } else {
                vehicleGrid
                drives
                notices
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                if plan.problems.isEmpty { Text(summary).foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Import") { run() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(!plan.problems.isEmpty || included.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 960, minHeight: 600)
        .onAppear {
            targets = plan.suggestedTargets(in: vehicles)
            imported = MileageImport.imported(in: business)
            rates = MileageRates(AppSettings.current(in: context))
        }
    }

    // MARK: Vehicles

    private var vehicleGrid: some View {
        Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 6) {
            GridRow {
                Text("In MileIQ").gridColumnAlignment(.leading)
                Text("Add to").gridColumnAlignment(.leading)
                Text("Business mi")
                Text("Commuting mi")
                Text("Personal mi")
                Text("At IRS rate")
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(plan.vehicles, id: \.self) { name in
                let rows = plan.rows.filter { $0.vehicle == name }
                GridRow {
                    Text(name.isEmpty ? "No vehicle set" : name)
                    Picker("Add to", selection: Binding(get: { targets[name] ?? .skip }, set: { targets[name] = $0 })) {
                        ForEach(vehicles) { Text($0.name).tag(MileageImport.Target.existing($0.persistentModelID)) }
                        Text(name.isEmpty ? "New vehicle" : "New vehicle “\(name)”").tag(MileageImport.Target.new)
                        Divider()
                        Text("Don't import").tag(MileageImport.Target.skip)
                    }
                    .labelsHidden().frame(width: 260)
                    miles(rows, .business).fontWeight(.semibold)
                    miles(rows, .commuting)
                    miles(rows, .personal)
                    Text(Cents.string(value(rows))).monospacedDigit()
                        .help("Business miles × the IRS standard rate for each date. Used only if the vehicle's method is Standard mileage rate.")
                }
            }
        }
    }

    private func miles(_ rows: [MileageImport.Row], _ kind: MileageKind) -> Text {
        Text(MileageImport.miles(rows.filter { $0.kind == kind }.reduce(0) { $0 + $1.tenthMiles })).monospacedDigit()
    }

    private func value(_ rows: [MileageImport.Row]) -> Int {
        rows.filter { $0.kind == .business }.reduce(0) { $0 + (rates?.value(tenthMiles: $1.tenthMiles, on: $1.date) ?? 0) }
    }

    // MARK: Drives

    private func vehicle(for name: String) -> Vehicle? {
        guard case .existing(let id) = targets[name] else { return nil }
        return vehicles.first { $0.persistentModelID == id }
    }

    private func status(_ r: MileageImport.Row) -> String {
        if (targets[r.vehicle] ?? .skip) == .skip { return "Skip" }
        guard let t = imported[r.key] else { return "New" }
        return MileageImport.isSame(t, r, vehicle: vehicle(for: r.vehicle)) ? "Same" : "Update"
    }

    private var drives: some View {
        FastTable(rows: plan.rows, columns: [
            FastColumn("", id: "status", width: 54, min: 50, max: 64, text: { status($0) }, style: { FastCellStyle(dimmed: ["Same", "Skip"].contains(status($0))) }),
            FastColumn("Date", width: 80, min: 76, max: 100, monospaced: true, text: { Day.string($0.date) }).sorted { $0.date },
            FastColumn("Type", width: 84, min: 76, max: 110, text: { $0.kind.title }, style: { FastCellStyle(dimmed: $0.kind != .business) })
                .sortedText { $0.kind.title },
            FastColumn("Miles", width: 60, min: 54, max: 80, align: .right, monospaced: true, text: { MileageImport.miles($0.tenthMiles) }).sorted { $0.tenthMiles },
            FastColumn("Vehicle", width: 110, min: 60, max: 200, text: { $0.vehicle }).sortedText { $0.vehicle },
            FastColumn("Purpose", width: 170, min: 80,
                       text: { $0.purpose.isEmpty && $0.kind == .business ? "No purpose" : $0.purpose },
                       style: { $0.purpose.isEmpty ? FastCellStyle(color: .systemOrange) : FastCellStyle(tooltip: $0.purpose) }).sortedText { $0.purpose },
            FastColumn("From", width: 160, min: 80, text: { $0.startPlace }, style: { FastCellStyle(dimmed: true, tooltip: $0.startPlace) }).sortedText { $0.startPlace },
            FastColumn("To", width: 160, min: 80, text: { $0.endPlace }, style: { FastCellStyle(dimmed: true, tooltip: $0.endPlace) }).sortedText { $0.endPlace },
        ], selection: $selection, fitsWidth: true)
        .frame(minHeight: 200)
    }

    // MARK: Things to know

    @ViewBuilder private var notices: some View {
        let missing = plan.missing(from: imported).count
        VStack(alignment: .leading, spacing: 5) {
            if !plan.isComplete { warning("The report has no Totals line at the end, so it may be cut short.") }
            if plan.unclassified > 0 { warning("\(count(plan.unclassified, "drive")) not classified in MileIQ left out.") }
            if plan.withoutPurpose > 0 {
                warning("\(count(plan.withoutPurpose, "business drive")) without a specific purpose. The IRS expects one for each; you can add them in MileIQ and import again.")
            }
            if typedIn > 0 { warning("\(count(typedIn, "trip")) typed in by hand on the same days. Check that they aren't the same drives.") }
            if otherRate > 0 { warning("MileIQ used a different rate for \(count(otherRate, "business drive")). MacMoney uses the IRS rate for each date.") }
            if plan.parkingTollsCents > 0 {
                warning("Parking and tolls of \(Cents.string(plan.parkingTollsCents)) aren't imported. Assign those charges to the vehicle in the register.")
            }
            if missing > 0 {
                Toggle("Remove \(count(missing, "drive")) imported earlier that this report no longer includes", isOn: $removeMissing)
                    .help("They were deleted, joined or unclassified in MileIQ. Leave this off if the report covers only some of your drives.")
            }
        }
        .font(.callout)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }

    private func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    private var typedIn: Int {
        Set(included.map(\.vehicle)).reduce(0) { total, name in
            let days = Set(included.filter { $0.vehicle == name }.map(\.date))
            return total + (vehicle(for: name)?.trips ?? []).filter { $0.sourceKey.isEmpty && days.contains($0.date) }.count
        }
    }

    private var otherRate: Int {
        included.filter { r in
            guard r.kind == .business, let theirs = r.rateCents, let ours = rates?.cents(on: r.date) else { return false }
            return abs(theirs - ours) > 0.01
        }.count
    }

    private var summary: String {
        let all = included.map(status)
        func n(_ s: String) -> Int { all.filter { $0 == s }.count }
        return "\(n("New")) new, \(n("Update")) to update, \(n("Same")) unchanged"
    }

    private func run() {
        do {
            try context.save()
            if FileManager.default.fileExists(atPath: Backup.storeURL.path) { try Backup.make(.beforeImport) }
            let r = try plan.apply(to: business, targets: targets, removeMissing: removeMissing, in: context)
            onDone("\(count(r.added, "drive")) added, \(r.updated) updated, \(r.unchanged) unchanged" + (r.removed > 0 ? ", \(r.removed) removed." : "."))
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
