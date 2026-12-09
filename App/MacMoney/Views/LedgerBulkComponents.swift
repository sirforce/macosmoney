import SwiftUI
import SwiftData
import AppKit

/// Compact picker to filter any ledger or search view by Business / Personal / Unreviewed / Missing Tax Line.
struct BusinessReviewFilterPicker: View {
    let businesses: [Business]
    @Binding var filter: BusinessReviewFilter

    var body: some View {
        Picker("Status", selection: $filter) {
            Text("All").tag(BusinessReviewFilter.all)
            Text("Unreviewed").tag(BusinessReviewFilter.unreviewed)
            Text("Business (any)").tag(BusinessReviewFilter.anyBusiness)
            Text("Personal").tag(BusinessReviewFilter.personal)
            Text("Missing Schedule C line").tag(BusinessReviewFilter.missingTaxLine)
            if !businesses.isEmpty {
                Divider()
                ForEach(businesses) { b in
                    Text(b.isActive ? b.name : "\(b.name) (inactive)")
                        .tag(BusinessReviewFilter.business(b.uuid))
                }
            }
        }
        .help("Filter by business, personal, unreviewed, or missing Schedule C line")
    }
}

/// Popover triggered by pressing `B` in a Register when multiple active businesses exist.
struct QuickBusinessPopover: View {
    @Environment(\.dismiss) private var dismiss
    let count: Int
    let businesses: [Business]
    let onChooseBusiness: (Business) -> Void
    let onPersonal: () -> Void
    let onAccountDefault: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Assign \(count == 1 ? "Transaction" : "\(count) Transactions")")
                .font(.headline)
            Divider()
            ForEach(businesses) { b in
                Button {
                    onChooseBusiness(b)
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "briefcase.fill").foregroundStyle(Color.accentColor)
                        Text(b.name)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }
            Divider()
            Button {
                onPersonal()
                dismiss()
            } label: {
                HStack {
                    Image(systemName: "person").foregroundStyle(.secondary)
                    Text("Personal")
                    Spacer()
                }
                .contentShape(Rectangle())
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
            Button {
                onAccountDefault()
                dismiss()
            } label: {
                HStack {
                    Image(systemName: "arrow.uturn.backward").foregroundStyle(.secondary)
                    Text("Account Default (Clear)")
                    Spacer()
                }
                .contentShape(Rectangle())
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 240)
    }
}

/// Bulk action bar shown when multiple rows are selected in Registers, Find Transactions, or Payees.
struct BulkEntryActionBar: View {
    let selectedCount: Int
    let selectedNetCents: Int
    let selectedTagSets: [Set<UUID>]
    let businesses: [Business]
    let categories: [String]
    var showClearedStatus: Bool = false
    var showDelete: Bool = false
    var samePayeeName: String? = nil

    let onAssignBusiness: (Business) -> Void
    let onPersonal: () -> Void
    let onAccountDefault: () -> Void
    let onTaxLine: (TaxLine?) -> Void
    let onBusinessPercent: (Int) -> Void
    let onToggleTag: (UUID, Bool) -> Void
    let onClearTags: () -> Void
    var onCategory: ((String) -> Void)? = nil
    var onStatus: ((ClearedStatus) -> Void)? = nil
    var onApplyPayee: (() -> Void)? = nil
    var onSaveRule: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    @State private var showTags = false

    private var activeBusinesses: [Business] { businesses.active }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Label("\(selectedCount) selected", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                Text("Net \(Cents.string(selectedNetCents))")
                    .monospacedDigit()
                    .foregroundStyle(selectedNetCents < 0 ? .red : .secondary)
                Spacer()
                if let payee = samePayeeName, let onApplyPayee {
                    Button("Apply to unreviewed “\(payee)”…", action: onApplyPayee)
                        .controlSize(.small)
                }
                if samePayeeName != nil, let onSaveRule {
                    Button("Save Payee Rule", action: onSaveRule)
                        .controlSize(.small)
                }
                if showDelete, let onDelete {
                    Button("Delete…", role: .destructive, action: onDelete)
                        .controlSize(.small)
                }
            }

            HStack(spacing: 8) {
                if activeBusinesses.count > 1 {
                    Menu {
                        ForEach(activeBusinesses) { b in
                            Button(b.name) { onAssignBusiness(b) }
                        }
                    } label: {
                        Label("Business", systemImage: "briefcase.fill")
                    }
                    .buttonStyle(.borderedProminent)
                } else if let only = activeBusinesses.first {
                    Button { onAssignBusiness(only) } label: {
                        Label("Business (\(only.name))", systemImage: "briefcase.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button("Personal", action: onPersonal)

                Button { showTags = true } label: { Label("Tags…", systemImage: "tag") }
                    .popover(isPresented: $showTags, arrowEdge: .top) {
                        QuickTagPopover(
                            count: selectedCount,
                            currentSets: selectedTagSets,
                            onToggle: onToggleTag,
                            onClearAll: onClearTags
                        )
                    }

                Menu("Tax Line") {
                    Button("Use category's line") { onTaxLine(nil) }
                    Divider()
                    ForEach([TaxLine.Part.income, .expenses, .cogs, .other], id: \.self) { part in
                        Section(part.rawValue) {
                            ForEach(TaxLine.allCases.filter { $0.part == part }) { line in
                                Button(line.label) { onTaxLine(line) }
                            }
                        }
                    }
                }
                .frame(maxWidth: 110)

                Menu("Business %") {
                    ForEach([100, 90, 80, 75, 60, 50, 40, 25, 10], id: \.self) { p in
                        Button("\(p)%") { onBusinessPercent(p) }
                    }
                }
                .frame(maxWidth: 115)

                if let onCategory, !categories.isEmpty {
                    Menu("Category") {
                        Button("None") { onCategory("") }
                        Divider()
                        ForEach(categories, id: \.self) { name in
                            Button(name) { onCategory(name) }
                        }
                    }
                    .frame(maxWidth: 115)
                }

                if showClearedStatus, let onStatus {
                    Menu("Status") {
                        ForEach(ClearedStatus.allCases, id: \.self) { s in
                            Button(s.rawValue.capitalized) { onStatus(s) }
                        }
                    }
                    .frame(maxWidth: 95)
                }

                Button("Account Default", action: onAccountDefault)
                    .help("Clear explicit business/personal tags on selected rows")

                Spacer()
                Text("⌘Z undoes bulk edits")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.background.secondary)
    }
}

/// Shared CSV exporter for filtered Register, Find Transactions, and Payees views.
enum LedgerCSVExporter {
    static func csv(rows: [EntryRow]) -> String {
        var out = [CSV.row([
            "Date", "Account", "Num", "Payee", "Category", "Memo",
            "Business", "Schedule C Line", "Business %", "Tags", "Status", "Amount"
        ])]
        for r in rows {
            let biz = r.isPersonal ? "Personal" : r.business
            out.append(CSV.row([
                Day.string(r.date),
                r.accountName,
                r.number,
                r.payee,
                r.category,
                r.memo,
                biz,
                r.taxLine,
                biz.isEmpty || r.isPersonal ? "" : "\(r.businessPercent)",
                r.tagNames.joined(separator: ", "),
                r.status.rawValue.capitalized,
                "\(Cents.decimal(r.amount))"
            ]))
        }
        return out.joined(separator: "\n") + "\n"
    }
}
