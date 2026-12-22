import SwiftUI
import SwiftData

/// Preview of an asset CSV before anything is saved: what's new, what will be updated, and each
/// year's total next to line 13 of the filed return.
struct AssetImportSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let business: Business
    let plan: AssetImport
    let existing: [Asset]
    var onDone: (String) -> Void

    @State private var checkYear = 0
    @State private var filed = ""
    @State private var error: String?

    private var overCost: Int { plan.rows.filter { $0.remainingCents < 0 }.count }

    var body: some View {
        let matched = plan.matches(in: existing)
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Assets into \(business.name)").font(.title2.bold())
            if !plan.problems.isEmpty {
                Label("Fix these in the file, then choose it again. Nothing has been imported.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                List(Array(plan.problems.enumerated()), id: \.offset) { Text($0.element) }
            } else {
                Text("\(plan.rows.count - matched.count) new, \(matched.count) already here (will be updated)")
                    .foregroundStyle(.secondary)
                Table(plan.rows) {
                    TableColumn("") { r in Text(matched[r.id] == nil ? "New" : "Update").font(.caption).foregroundStyle(.secondary) }.width(48)
                    TableColumn("Asset") { r in Text(r.name) }.width(min: 150, ideal: 220)
                    TableColumn("In service") { r in Text(Day.string(r.placedInService)).monospacedDigit() }.width(76)
                    TableColumn("Cost") { r in money(r.costCents) }.width(90)
                    TableColumn("Prior") { r in money(r.priorCents) }.width(90)
                    TableColumnForEach(plan.years, id: \.self) { y in
                        TableColumn(plan.estimatedYears.contains(y) ? "\(String(y)) est" : String(y)) { r in money(r.years[y] ?? 0) }.width(86)
                    }
                    TableColumn("Remaining") { r in money(r.remainingCents).foregroundStyle(r.remainingCents < 0 ? .red : .primary) }.width(90)
                }
                if overCost > 0 {
                    Label("\(overCost) \(overCost == 1 ? "asset has" : "assets have") more depreciation than cost. Check them against the schedule or ask your accountant; you can still import.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.callout)
                }
                if !plan.years.isEmpty { lineCheck }
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Import") { run() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(!plan.problems.isEmpty)
            }
        }
        .padding(20)
        .frame(minWidth: 1020, minHeight: 520)
        .onAppear { checkYear = plan.years.last { !plan.estimatedYears.contains($0) } ?? plan.years.last ?? 0 }
    }

    private var lineCheck: some View {
        HStack(spacing: 10) {
            Picker("Check tax year", selection: $checkYear) {
                ForEach(plan.years, id: \.self) { Text(String($0)).tag($0) }
            }
            .frame(width: 190)
            Text("File total \(Cents.string(plan.total(checkYear)))").monospacedDigit().fontWeight(.semibold)
            TextField("Line 13 on your return", text: $filed).frame(width: 170)
            if let cents = Cents.parse(filed) {
                let diff = plan.total(checkYear) - cents
                if diff == 0 {
                    Label("Matches", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Label("Off by \(Cents.string(abs(diff)))", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            Spacer()
        }
    }

    private func money(_ cents: Int) -> some View {
        Text(Cents.string(cents)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func run() {
        do {
            try context.save()
            if FileManager.default.fileExists(atPath: Backup.storeURL.path) { try Backup.make(.beforeImport) }
            let r = try plan.apply(to: business, in: context)
            onDone("\(r.added) added, \(r.updated) updated.")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
