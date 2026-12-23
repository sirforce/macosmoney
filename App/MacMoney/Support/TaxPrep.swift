import Foundation
import SwiftData
import AppKit
import CoreGraphics

/// Pre-flight Schedule C audit, per-account review progress, and Category × Tax Line matrix
/// for getting checking, credit card, and purchase ledgers ready for an accountant.
struct TaxPrepAudit {
    struct AccountProgress: Identifiable {
        let id: PersistentIdentifier
        let accountUUID: UUID
        let name: String
        let kind: AccountKind
        let accountBusinessName: String?
        let total: Int
        let reviewed: Int
        let unreviewed: Int
        let businessCount: Int
        let missingLineCount: Int
        let unreviewedCents: Int

        var percentReviewed: Double {
            total == 0 ? 1 : Double(reviewed) / Double(total)
        }
    }

    struct AuditFinding: Identifiable {
        enum Severity: Int, Comparable {
            case info, warning, problem
            static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
        }
        struct Example: Identifiable {
            let id = UUID()
            let date: Date
            let title: String
            let detail: String
            let cents: Int
            let entryID: PersistentIdentifier?
            let accountID: PersistentIdentifier?
            let purchaseUUID: UUID?
        }
        let id = UUID()
        let severity: Severity
        let title: String
        let detail: String
        let count: Int
        let totalCents: Int
        let examples: [Example]
    }

    struct CategoryLineSummary: Identifiable {
        let id: String
        let source: String          // "Register" or "Purchases"
        let category: String
        let business: String
        let taxLineCode: String
        let taxLineLabel: String
        let count: Int
        let totalCents: Int
    }

    let range: ClosedRange<Date>
    let businessFilterUUID: UUID?
    var accounts: [AccountProgress] = []
    var findings: [AuditFinding] = []
    var matrix: [CategoryLineSummary] = []

    var problemCount: Int { findings.filter { $0.severity == .problem }.count }
    var warningCount: Int { findings.filter { $0.severity == .warning }.count }
    var totalUnreviewed: Int { accounts.reduce(0) { $0 + $1.unreviewed } }
    var isClean: Bool { problemCount == 0 && warningCount == 0 }

    /// Equipment purchases that aren't in the asset list, so nothing is deducted for them.
    @MainActor
    private static func equipmentFindings(_ reports: [ScheduleCReport], context: ModelContext) -> [AuditFinding] {
        var examples: [AuditFinding.Example] = []
        for report in reports {
            for p in report.missingAssets {
                let entry = p.isPurchaseItem ? nil : context.model(for: p.model) as? Entry
                let root = entry?.splitParent ?? entry
                let item = p.isPurchaseItem ? context.model(for: p.model) as? PurchaseItem : nil
                examples.append(.init(date: p.date, title: p.payee.nilIfBlank ?? p.title, detail: [report.business, p.detail].filter { !$0.isEmpty }.joined(separator: " · "),
                                      cents: p.cents, entryID: root?.persistentModelID, accountID: root?.account?.persistentModelID,
                                      purchaseUUID: item?.purchase?.uuid))
            }
        }
        guard !examples.isEmpty else { return [] }
        return [AuditFinding(
            severity: .warning, title: "Equipment purchases not in Assets",
            detail: "Nothing is deducted for these yet. On the business's Schedule C or Assets tab, click Create Assets… and ask your accountant how to depreciate them.",
            count: examples.count, totalCents: examples.reduce(0) { $0 + $1.cents }, examples: examples)]
    }

    /// Home office details that leave line 30 missing or wrong.
    @MainActor
    private static func homeOfficeFindings(_ reports: [ScheduleCReport], range: ClosedRange<Date>) -> [AuditFinding] {
        reports.compactMap { report in
            guard let h = report.homeOffice, !h.reminders.isEmpty else { return nil }
            let cents = h.isChosen ? h.line30Cents : max(h.simplifiedAllowed, h.regular.allowed)
            return AuditFinding(
                severity: .warning, title: "Check the home office", detail: h.reminders.joined(separator: " "), count: 1, totalCents: cents,
                examples: [.init(date: range.upperBound, title: "Business use of home", detail: "\(report.business) · Home Office tab",
                                 cents: cents, entryID: nil, accountID: nil, purchaseUUID: nil)])
        }
    }

    /// Vehicles whose miles and costs don't add up to the deduction they look like.
    @MainActor
    private static func vehicleFindings(range: ClosedRange<Date>, businesses: [Business]) -> [AuditFinding] {
        businesses.flatMap { biz in
            (biz.vehicles ?? []).compactMap { v -> AuditFinding? in
                let miles = (v.trips ?? []).filter { $0.kind == .business && range.contains($0.date) }.reduce(0) { $0 + $1.tenthMiles }
                let costs = v.costs(in: range), total = costs.values.reduce(0, +)
                guard let reminder = Vehicle.reminder(usesStandardRate: v.usesStandardRate, businessTenths: miles, costs: costs) else { return nil }
                return AuditFinding(
                    severity: .warning, title: "\(v.name): check its miles and costs", detail: reminder, count: 1, totalCents: total,
                    examples: [.init(date: range.upperBound, title: v.name, detail: "\(biz.name) · \(MileageImport.miles(miles)) business miles",
                                     cents: total, entryID: nil, accountID: nil, purchaseUUID: nil)])
            }
        }
    }

    /// Depreciation still entered as an estimate, and assets written off by more than they cost.
    @MainActor
    private static func assetFindings(range: ClosedRange<Date>, businesses: [Business], context: ModelContext) -> [AuditFinding] {
        var estimated: [AuditFinding.Example] = [], overCost: [AuditFinding.Example] = []
        for biz in businesses {
            for a in Asset.all(for: biz, in: context) where a.depreciationCents(in: range) != 0 {
                func example(_ detail: String, _ cents: Int) -> AuditFinding.Example {
                    .init(date: a.placedInService ?? range.lowerBound, title: a.name, detail: "\(biz.name) · \(detail)", cents: cents,
                          entryID: nil, accountID: nil, purchaseUUID: nil)
                }
                if a.isEstimated(in: range) { estimated.append(example("Line 13", a.depreciationCents(in: range))) }
                let remaining = a.remainingCents(through: Day.year(of: range.upperBound))
                if a.costCents > 0 && remaining < 0 {
                    overCost.append(example("cost \(Cents.string(a.costCents))", -remaining))
                }
            }
        }
        var findings: [AuditFinding] = []
        if !estimated.isEmpty {
            findings.append(AuditFinding(
                severity: .warning, title: "Depreciation still marked as an estimate",
                detail: "Replace these with the amounts from the filed depreciation schedule, then untick Estimate on the business's Assets tab.",
                count: estimated.count, totalCents: estimated.reduce(0) { $0 + $1.cents }, examples: estimated))
        }
        if !overCost.isEmpty {
            findings.append(AuditFinding(
                severity: .warning, title: "Assets depreciated beyond their cost",
                detail: "Total depreciation can't exceed cost. A common cause is Section 179 from an earlier year that didn't carry over when the return moved to new software. Ask your accountant.",
                count: overCost.count, totalCents: overCost.reduce(0) { $0 + $1.cents }, examples: overCost))
        }
        return findings
    }

    @MainActor
    static func run(range: ClosedRange<Date>, business: Business? = nil, context: ModelContext) -> TaxPrepAudit {
        var audit = TaxPrepAudit(range: range, businessFilterUUID: business?.uuid)
        let lower = range.lowerBound, upper = range.upperBound

        let allAccounts = ((try? context.fetch(FetchDescriptor<Account>())) ?? []).inSidebarOrder
        let entries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.date >= lower && $0.date <= upper }))) ?? []
        let purchases = (try? context.fetch(FetchDescriptor<Purchase>())) ?? []
        let allBusinesses = (try? context.fetch(FetchDescriptor<Business>())) ?? []
        let bizByUUID = Dictionary(allBusinesses.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })

        // Resolve linked entries for purchases (including across date boundaries).
        var entryByUUID: [UUID: Entry] = [:]
        for e in entries where !e.isSplitLine { entryByUUID[e.uuid] = e }
        let missingLinked = Set(purchases.compactMap(\.entryUUID)).subtracting(entryByUUID.keys)
        for id in missingLinked {
            if let e = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.uuid == id })))?.first {
                entryByUUID[id] = e
            }
        }
        let replacedEntryUUIDs = Set(purchases.compactMap { $0.hasReviewedItems ? $0.entryUUID : nil })

        // 1. Per-account review progress (checking, credit card, etc.).
        let entriesByAccount = Dictionary(grouping: entries.filter { !$0.isVoid && !$0.isSplitLine && !$0.isTransfer }) { $0.account?.persistentModelID }
        for acct in allAccounts {
            let list = entriesByAccount[acct.persistentModelID] ?? []
            if acct.isClosed && list.isEmpty { continue }
            var reviewed = 0, unreviewed = 0, bizCount = 0, missingLine = 0, unreviewedCents = 0
            for e in list {
                let effectiveBiz = e.effectiveBusiness
                if let biz = effectiveBiz {
                    reviewed += 1
                    if business == nil || biz.uuid == business?.uuid {
                        bizCount += 1
                        if !replacedEntryUUIDs.contains(e.uuid) && !e.isSplit && e.vehicle == nil && e.effectiveTaxLine == nil {
                            missingLine += 1
                        }
                    }
                } else if e.isPersonal || replacedEntryUUIDs.contains(e.uuid) {
                    reviewed += 1
                } else {
                    unreviewed += 1
                    unreviewedCents += abs(e.amountCents)
                }
            }
            audit.accounts.append(AccountProgress(
                id: acct.persistentModelID,
                accountUUID: acct.uuid,
                name: acct.name,
                kind: acct.kind,
                accountBusinessName: acct.business?.name,
                total: list.count,
                reviewed: reviewed,
                unreviewed: unreviewed,
                businessCount: bizCount,
                missingLineCount: missingLine,
                unreviewedCents: unreviewedCents
            ))
        }

        // 2. Collect audit findings & Category × Line matrix.
        var missingLineExamples: [AuditFinding.Example] = []
        var missingLineCents = 0
        var largeExpenseExamples: [AuditFinding.Example] = []
        var largeExpenseCents = 0
        var missingPurposeExamples: [AuditFinding.Example] = []
        var missingPurposeCents = 0
        var unreviewedEntryExamples: [AuditFinding.Example] = []
        var unreviewedEntryCents = 0
        var unreviewedPurchaseExamples: [AuditFinding.Example] = []
        var unreviewedPurchaseCents = 0
        var unlinkedPurchaseExamples: [AuditFinding.Example] = []
        var unlinkedPurchaseCents = 0
        var transferWithLineExamples: [AuditFinding.Example] = []
        var transferWithLineCents = 0

        struct MatrixKey: Hashable {
            let source: String
            let category: String
            let business: String
            let taxLineCode: String
            let taxLineLabel: String
        }
        var matrixAccum: [MatrixKey: (count: Int, cents: Int)] = [:]

        // Duplicate detection key: account + day + cents + lowercased payee
        struct DupKey: Hashable {
            let account: PersistentIdentifier?
            let day: Date
            let cents: Int
            let payee: String
        }
        var dupBuckets: [DupKey: [Entry]] = [:]

        for e in entries where !e.isVoid && !e.isSplit {
            let root = e.splitParent ?? e
            let payeeName = root.payee?.name ?? ""
            let acctName = root.account?.name ?? ""

            if !e.isSplitLine && !e.isTransfer && !payeeName.isEmpty {
                let dk = DupKey(account: root.account?.persistentModelID, day: e.date, cents: e.amountCents, payee: payeeName.lowercased())
                dupBuckets[dk, default: []].append(e)
            }

            if e.isTransfer {
                if let line = e.taxLine, let biz = e.effectiveBusiness, (business == nil || biz.uuid == business?.uuid) {
                    transferWithLineCents += abs(e.amountCents)
                    transferWithLineExamples.append(.init(
                        date: e.date, title: "\(payeeName.isEmpty ? "Transfer" : payeeName) (\(acctName))",
                        detail: "Marked as Line \(line.rawValue) (\(biz.name))", cents: abs(e.amountCents),
                        entryID: root.persistentModelID, accountID: root.account?.persistentModelID, purchaseUUID: nil
                    ))
                }
                continue
            }

            if replacedEntryUUIDs.contains(root.uuid) { continue }

            let effectiveBiz = e.effectiveBusiness
            if effectiveBiz == nil && !e.isPersonal {
                if business == nil {
                    unreviewedEntryCents += abs(e.amountCents)
                    unreviewedEntryExamples.append(.init(
                        date: e.date, title: payeeName.isEmpty ? "(No payee)" : payeeName,
                        detail: "\(acctName)\(e.category.map { " · \($0.fullName)" } ?? "")",
                        cents: abs(e.amountCents),
                        entryID: root.persistentModelID, accountID: root.account?.persistentModelID, purchaseUUID: nil
                    ))
                }
                continue
            }

            guard let biz = effectiveBiz, (business == nil || biz.uuid == business?.uuid) else { continue }
            let pct = max(0, min(100, e.businessPercent))
            let portion = Int((Double(abs(e.amountCents)) * Double(pct) / 100).rounded())

            if e.vehicle == nil {
                if let line = e.effectiveTaxLine {
                    let key = MatrixKey(source: "Register", category: e.category?.fullName ?? "(no category)",
                                        business: biz.name, taxLineCode: line.rawValue, taxLineLabel: line.label)
                    var cur = matrixAccum[key] ?? (0, 0)
                    cur.count += 1
                    cur.cents += line.part == .income ? Int((Double(e.amountCents) * Double(pct) / 100).rounded()) : portion
                    matrixAccum[key] = cur

                    // IRS $2,500 de minimis safe harbor check
                    if line.part == .expenses && portion >= 250_000 {
                        largeExpenseCents += portion
                        largeExpenseExamples.append(.init(
                            date: e.date, title: payeeName.isEmpty ? (e.category?.fullName ?? "Expense") : payeeName,
                            detail: "\(biz.name) · Line \(line.rawValue) · \(acctName) — confirm expense vs depreciable asset",
                            cents: portion, entryID: root.persistentModelID, accountID: root.account?.persistentModelID, purchaseUUID: nil
                        ))
                    }
                    // Meals / Travel missing business purpose/memo
                    if (line == .meals || line == .travel) && (e.memo ?? root.memo ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        missingPurposeCents += portion
                        missingPurposeExamples.append(.init(
                            date: e.date, title: payeeName.isEmpty ? line.title : payeeName,
                            detail: "\(biz.name) · \(line.label) · add a memo describing business purpose",
                            cents: portion, entryID: root.persistentModelID, accountID: root.account?.persistentModelID, purchaseUUID: nil
                        ))
                    }
                } else {
                    missingLineCents += portion
                    missingLineExamples.append(.init(
                        date: e.date, title: payeeName.isEmpty ? "(No payee)" : payeeName,
                        detail: "\(biz.name) · \(acctName)\(e.category.map { " · \($0.fullName)" } ?? "")",
                        cents: portion, entryID: root.persistentModelID, accountID: root.account?.persistentModelID, purchaseUUID: nil
                    ))
                }
            }
        }

        // Purchases & PurchaseItems
        for p in purchases {
            let linked = p.entryUUID.flatMap { entryByUUID[$0] }
            if let linked, linked.isVoid { continue }
            let effectiveDate = linked?.date ?? p.chargeDate
            guard range.contains(effectiveDate) else { continue }

            // Unreviewed linked purchase on a business account
            if let linked, !p.hasReviewedItems, p.hasUnreviewedItems,
               let biz = linked.effectiveBusiness, (business == nil || biz.uuid == business?.uuid) {
                unreviewedPurchaseCents += abs(linked.amountCents)
                unreviewedPurchaseExamples.append(.init(
                    date: linked.date, title: "\(p.vendor) \(p.orderNumber)".trimmingCharacters(in: .whitespaces),
                    detail: "\(biz.name) · \(linked.account?.name ?? "") · \((p.items ?? []).filter { !$0.isHidden }.count) unreviewed item(s)",
                    cents: abs(linked.amountCents), entryID: linked.persistentModelID, accountID: linked.account?.persistentModelID, purchaseUUID: p.uuid
                ))
            }

            var hasBusinessItemForScope = false
            for pi in p.sortedItems where !pi.isHidden && !pi.returned {
                guard let bid = pi.businessUUID, let biz = bizByUUID[bid], (business == nil || biz.uuid == business?.uuid) else { continue }
                hasBusinessItemForScope = true
                let pct = max(0, min(100, pi.businessPercent))
                let portion = Int((Double(pi.amountCents) * Double(pct) / 100).rounded())

                if let line = pi.taxLine {
                    let dept = pi.department.isEmpty ? "Itemized Purchases" : pi.department
                    let key = MatrixKey(source: "Purchases", category: dept,
                                        business: biz.name, taxLineCode: line.rawValue, taxLineLabel: line.label)
                    var cur = matrixAccum[key] ?? (0, 0)
                    cur.count += 1
                    cur.cents += portion
                    matrixAccum[key] = cur

                    if line.part == .expenses && portion >= 250_000 {
                        largeExpenseCents += portion
                        largeExpenseExamples.append(.init(
                            date: effectiveDate, title: "\(p.vendor): \(pi.shortName)",
                            detail: "\(biz.name) · Line \(line.rawValue) — confirm expense vs depreciable asset",
                            cents: portion, entryID: nil, accountID: nil, purchaseUUID: p.uuid
                        ))
                    }
                    if (line == .meals || line == .travel)
                        && pi.purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && pi.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        missingPurposeCents += portion
                        missingPurposeExamples.append(.init(
                            date: effectiveDate, title: "\(p.vendor): \(pi.shortName)",
                            detail: "\(biz.name) · \(line.label) · add a business purpose in Purchases",
                            cents: portion, entryID: nil, accountID: nil, purchaseUUID: p.uuid
                        ))
                    }
                } else {
                    missingLineCents += portion
                    missingLineExamples.append(.init(
                        date: effectiveDate, title: "\(p.vendor): \(pi.shortName)",
                        detail: "\(biz.name) · Purchase item missing Schedule C line",
                        cents: portion, entryID: nil, accountID: nil, purchaseUUID: p.uuid
                    ))
                }
            }

            if hasBusinessItemForScope && p.entryUUID == nil {
                let cents = p.sortedItems.filter { !$0.isHidden && !$0.returned && (business == nil || $0.businessUUID == business?.uuid) }
                    .reduce(0) { $0 + $1.businessCents }
                unlinkedPurchaseCents += cents
                unlinkedPurchaseExamples.append(.init(
                    date: effectiveDate, title: "\(p.vendor) \(p.orderNumber)".trimmingCharacters(in: .whitespaces),
                    detail: "Business purchase not linked to a card/bank charge — verify charge isn't also business-tagged",
                    cents: cents, entryID: nil, accountID: nil, purchaseUUID: p.uuid
                ))
            }
        }

        // Build findings list ordered by severity
        if !missingLineExamples.isEmpty {
            audit.findings.append(AuditFinding(
                severity: .problem,
                title: "Business items missing a Schedule C line",
                detail: "These transactions or purchase items count toward a business but aren't mapped to a Schedule C line yet, so they are omitted from line totals.",
                count: missingLineExamples.count, totalCents: missingLineCents,
                examples: missingLineExamples.sorted { $0.date > $1.date }
            ))
        }
        if !unreviewedEntryExamples.isEmpty {
            audit.findings.append(AuditFinding(
                severity: .warning,
                title: "Unreviewed transactions in mixed accounts",
                detail: "These checking/credit card entries haven't been marked Business or Personal yet. Review them so no deductible expenses are missed.",
                count: unreviewedEntryExamples.count, totalCents: unreviewedEntryCents,
                examples: unreviewedEntryExamples.sorted { $0.date > $1.date }
            ))
        }
        if !unreviewedPurchaseExamples.isEmpty {
            audit.findings.append(AuditFinding(
                severity: .warning,
                title: "Unreviewed linked purchases on business accounts",
                detail: "These linked orders on business accounts haven't been itemized yet — they currently count as the full charge until reviewed.",
                count: unreviewedPurchaseExamples.count, totalCents: unreviewedPurchaseCents,
                examples: unreviewedPurchaseExamples.sorted { $0.date > $1.date }
            ))
        }
        if !largeExpenseExamples.isEmpty {
            audit.findings.append(AuditFinding(
                severity: .warning,
                title: "Single business expenses of $2,500 or more",
                detail: "Above the IRS $2,500 de minimis safe harbor threshold — verify with your accountant whether these should be Equipment / Asset Purchases (depreciated) instead of expensed.",
                count: largeExpenseExamples.count, totalCents: largeExpenseCents,
                examples: largeExpenseExamples.sorted { $0.cents > $1.cents }
            ))
        }
        if !missingPurposeExamples.isEmpty {
            audit.findings.append(AuditFinding(
                severity: .info,
                title: "Meals or travel missing a business purpose / memo",
                detail: "IRS substantiation rules require documenting the business purpose for meals (Line 24b) and travel (Line 24a).",
                count: missingPurposeExamples.count, totalCents: missingPurposeCents,
                examples: missingPurposeExamples.sorted { $0.date > $1.date }
            ))
        }

        let dupGroups = dupBuckets.values.filter { $0.count > 1 }
        if !dupGroups.isEmpty {
            var dupExamples: [AuditFinding.Example] = []
            var dupCents = 0
            for group in dupGroups {
                let first = group[0]
                dupCents += abs(first.amountCents) * (group.count - 1)
                dupExamples.append(.init(
                    date: first.date,
                    title: "\(first.payee?.name ?? "") ×\(group.count)",
                    detail: "\(first.account?.name ?? "") · same date, payee, and amount",
                    cents: abs(first.amountCents),
                    entryID: first.persistentModelID, accountID: first.account?.persistentModelID, purchaseUUID: nil
                ))
            }
            audit.findings.append(AuditFinding(
                severity: .warning,
                title: "Possible duplicate transactions",
                detail: "Multiple transactions on the same account, date, payee, and amount. Confirm they aren't double-entered.",
                count: dupGroups.count, totalCents: dupCents,
                examples: dupExamples.sorted { $0.date > $1.date }
            ))
        }

        if !unlinkedPurchaseExamples.isEmpty {
            audit.findings.append(AuditFinding(
                severity: .info,
                title: "Unlinked business purchases",
                detail: "These business-tagged purchases aren't linked to a bank/card charge. That's fine for cash or gift cards, otherwise link them to avoid double-counting.",
                count: unlinkedPurchaseExamples.count, totalCents: unlinkedPurchaseCents,
                examples: unlinkedPurchaseExamples.sorted { $0.date > $1.date }
            ))
        }

        if !transferWithLineExamples.isEmpty {
            audit.findings.append(AuditFinding(
                severity: .info,
                title: "Transfers with an explicit Schedule C line",
                detail: "Transfers are normally skipped; verify these were intentionally given a tax line (and aren't credit card payments).",
                count: transferWithLineExamples.count, totalCents: transferWithLineCents,
                examples: transferWithLineExamples.sorted { $0.date > $1.date }
            ))
        }

        let assetBusinesses = business.map { [$0] } ?? ((try? context.fetch(FetchDescriptor<Business>())) ?? [])
        audit.findings += assetFindings(range: range, businesses: assetBusinesses, context: context)
        audit.findings += vehicleFindings(range: range, businesses: assetBusinesses)
        let reports = assetBusinesses.map { ScheduleCReport(business: $0, range: range, context: context) }
        audit.findings += equipmentFindings(reports, context: context)
        audit.findings += homeOfficeFindings(reports, range: range)

        audit.findings.sort { $0.severity > $1.severity }
        audit.matrix = matrixAccum.map { k, v in
            CategoryLineSummary(
                id: "\(k.source)|\(k.category)|\(k.business)|\(k.taxLineCode)",
                source: k.source, category: k.category, business: k.business,
                taxLineCode: k.taxLineCode, taxLineLabel: k.taxLineLabel,
                count: v.count, totalCents: v.cents
            )
        }
        .sorted { ($0.business, $0.taxLineCode, -$0.totalCents) < ($1.business, $1.taxLineCode, -$1.totalCents) }

        return audit
    }
}

/// Starter tags and lookup helpers for tracking New York / state-specific tax items separately
/// from federal IRS Schedule C lines.
enum StateTaxTags {
    static let starterDefs: [(name: String, color: TagColor, notes: String)] = [
        ("NY Sales Tax", .indigo, "New York sales tax collected or remitted (tracked separately from federal Schedule C)."),
        ("NY State Tax", .purple, "New York state-specific tax item or adjustment."),
        ("Estimated Tax (State)", .orange, "Quarterly state estimated income tax payment."),
        ("Estimated Tax (Federal)", .red, "Quarterly federal estimated income tax payment."),
        ("State Adjustment", .teal, "Item requiring a state-vs-federal tax adjustment."),
    ]

    /// Creates any missing NY/State starter tags and returns how many new tags were added.
    @MainActor
    @discardableResult
    static func ensureStarterTags(in context: ModelContext) -> Int {
        let existing = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
        var added = 0
        for def in starterDefs {
            if !existing.contains(where: { $0.name.caseInsensitiveCompare(def.name) == .orderedSame }) {
                let t = Tag(name: def.name, color: def.color)
                t.notes = def.notes
                context.insert(t)
                added += 1
            }
        }
        if added > 0 { try? context.save() }
        return added
    }

    /// Pre-selects tags that look state/NY tax-related when opening the Accountant Export sheet.
    static func suggestedStateTagIDs(in tags: [Tag]) -> Set<UUID> {
        let keywords = ["ny ", "new york", "state tax", "sales tax", "estimated tax", "state adjustment", "ubt"]
        return Set(tags.filter { tag in
            let lower = tag.name.lowercased()
            return keywords.contains { lower.contains($0) }
        }.map(\.uuid))
    }
}

/// Generates a full Accountant Export Package (multi-CSV folder + printable PDF summary) for one or more businesses.
@MainActor
enum AccountantExporter {
    struct StateTaggedItem {
        let date: Date
        let source: String
        let account: String
        let payee: String
        let detail: String
        let business: String
        let tags: [String]
        let cents: Int
    }

    /// Exports a self-contained folder of CSVs plus a printable multi-page PDF summary for each business.
    /// Returns the URLs of all written files.
    @discardableResult
    static func exportPackage(
        for businesses: [Business],
        range: ClosedRange<Date>,
        stateTagIDs: Set<UUID> = [],
        context: ModelContext,
        to folderURL: URL
    ) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        var written: [URL] = []

        for biz in businesses {
            let targetDir = businesses.count == 1
                ? folderURL
                : folderURL.appendingPathComponent(sanitize(biz.name), isDirectory: true)
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)

            let report = ScheduleCReport(business: biz, range: range, context: context)
            let audit = TaxPrepAudit.run(range: range, business: biz, context: context)
            let stateItems = collectStateTaggedItems(for: biz, range: range, stateTagIDs: stateTagIDs, context: context)

            // 1. Schedule C CSV
            let scURL = targetDir.appendingPathComponent("01-Schedule-C.csv")
            try report.csv().write(to: scURL, atomically: true, encoding: .utf8)
            written.append(scURL)

            // 2. Profit & Loss CSV
            let plURL = targetDir.appendingPathComponent("02-Profit-and-Loss.csv")
            try profitLossCSV(for: biz, report: report, range: range).write(to: plURL, atomically: true, encoding: .utf8)
            written.append(plURL)

            // 3. Full Transactions & Purchases Audit Trail CSV (with Receipt Filenames & Tags)
            let detailURL = targetDir.appendingPathComponent("03-Transactions-and-Purchases-Detail.csv")
            try detailAuditCSV(for: biz, report: report).write(to: detailURL, atomically: true, encoding: .utf8)
            written.append(detailURL)

            // 4. Vehicles & Mileage CSV (when present)
            if !report.vehicles.isEmpty {
                let vURL = targetDir.appendingPathComponent("04-Vehicles-and-Mileage.csv")
                try vehiclesCSV(report: report).write(to: vURL, atomically: true, encoding: .utf8)
                written.append(vURL)
            }

            // 5. Assets & Depreciation CSV (when present)
            if !report.assets.isEmpty {
                let aURL = targetDir.appendingPathComponent("05-Assets-and-Depreciation.csv")
                try assetsCSV(report: report).write(to: aURL, atomically: true, encoding: .utf8)
                written.append(aURL)
            }

            // 6. State / NY Tax Tagged Items CSV (when present)
            if !stateItems.isEmpty {
                let stURL = targetDir.appendingPathComponent("06-State-Tax-Items.csv")
                try stateItemsCSV(business: biz.name, range: range, items: stateItems).write(to: stURL, atomically: true, encoding: .utf8)
                written.append(stURL)
            }

            // Home office worksheet, both methods (when set up)
            if let h = report.homeOffice, !h.setup.isEmpty {
                let hURL = targetDir.appendingPathComponent("07-Home-Office.csv")
                try h.csv(business: biz.name).write(to: hURL, atomically: true, encoding: .utf8)
                written.append(hURL)
            }

            // Printable Accountant Summary PDF
            let pdfURL = targetDir.appendingPathComponent("00-Accountant-Summary.pdf")
            try renderSummaryPDF(business: biz, report: report, audit: audit, stateItems: stateItems, to: pdfURL)
            written.append(pdfURL)
        }
        return written
    }

    static func collectStateTaggedItems(
        for business: Business,
        range: ClosedRange<Date>,
        stateTagIDs: Set<UUID>,
        context: ModelContext
    ) -> [StateTaggedItem] {
        guard !stateTagIDs.isEmpty else { return [] }
        let lower = range.lowerBound, upper = range.upperBound
        let entries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.date >= lower && $0.date <= upper }))) ?? []
        let purchases = (try? context.fetch(FetchDescriptor<Purchase>())) ?? []
        let tags = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
        let lookup = TagStore.lookup(tags)
        let entryByUUID = Dictionary(entries.filter { !$0.isSplitLine }.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })

        var out: [StateTaggedItem] = []
        var linkedCovered = Set<UUID>()

        for p in purchases {
            let linked = p.entryUUID.flatMap { entryByUUID[$0] }
            let effDate = linked?.date ?? p.chargeDate
            guard range.contains(effDate) else { continue }
            for pi in p.sortedItems where !pi.isHidden && !pi.returned && !pi.tags.isDisjoint(with: stateTagIDs) {
                if pi.businessUUID != nil && pi.businessUUID != business.uuid { continue }
                if let eid = p.entryUUID { linkedCovered.insert(eid) }
                out.append(StateTaggedItem(
                    date: effDate, source: "Purchase", account: linked?.account?.name ?? "Unlinked purchase",
                    payee: p.vendor, detail: pi.name,
                    business: pi.businessUUID == business.uuid ? business.name : "Personal / General",
                    tags: TagCodec.sortedNames(for: pi.tags, lookup: lookup), cents: -pi.amountCents
                ))
            }
        }
        for e in entries where !e.isVoid && !e.isSplitLine && !e.tags.isDisjoint(with: stateTagIDs) {
            if linkedCovered.contains(e.uuid) { continue }
            if let eb = e.effectiveBusiness, eb.uuid != business.uuid { continue }
            out.append(StateTaggedItem(
                date: e.date, source: "Register", account: e.account?.name ?? "",
                payee: e.payee?.name ?? "", detail: e.memo ?? e.category?.fullName ?? "",
                business: e.effectiveBusiness?.name ?? "Personal / General",
                tags: TagCodec.sortedNames(for: e.tags, lookup: lookup), cents: e.amountCents
            ))
        }
        return out.sorted { $0.date < $1.date }
    }

    private static func profitLossCSV(for business: Business, report: ScheduleCReport, range: ClosedRange<Date>) -> String {
        var out = [CSV.row(["Profit & Loss", business.name, "\(Day.string(range.lowerBound)) – \(Day.string(range.upperBound))"]), ""]
        out.append(CSV.row(["Section", "Line", "Description", "Deductible Amount"]))
        for line in TaxLine.allCases where line.part == .income && report.cents(line) != 0 {
            out.append(CSV.row(["Income", line.rawValue, line.title, "\(Cents.decimal(report.cents(line)))"]))
        }
        out.append(CSV.row(["Income", "7", "Gross Income", "\(Cents.decimal(report.grossIncome))"]))
        for line in TaxLine.allCases where line.part == .cogs && report.cents(line) != 0 {
            out.append(CSV.row(["COGS", line.rawValue, line.title, "\(Cents.decimal(report.cents(line)))"]))
        }
        for line in TaxLine.allCases where line.part == .expenses && line != .homeOffice && report.cents(line) != 0 {
            out.append(CSV.row(["Expense", line.rawValue, line.title, "\(Cents.decimal(report.cents(line)))"]))
        }
        out.append(CSV.row(["Expense", "28", "Total Expenses", "\(Cents.decimal(report.totalExpenses))"]))
        out.append(CSV.row(["Summary", "29", "Tentative Profit (Loss)", "\(Cents.decimal(report.tentativeProfit))"]))
        out.append(CSV.row(["Expense", "30", TaxLine.homeOffice.title, "\(Cents.decimal(report.cents(.homeOffice)))"]))
        out.append(CSV.row(["Summary", "31", "Net Profit (Loss)", "\(Cents.decimal(report.netProfit))"]))
        return out.joined(separator: "\n") + "\n"
    }

    private static func detailAuditCSV(for business: Business, report: ScheduleCReport) -> String {
        var out = [CSV.row([
            "Source", "Schedule C Line", "Date", "Account", "Payee / Vendor",
            "Category / Item", "Memo / Purpose", "Business %", "Deductible %",
            "Business Amount", "Deductible Amount", "Tags", "Receipt Files"
        ])]
        for line in TaxLine.allCases {
            for i in report.lines[line]?.items ?? [] {
                let ded = i.cents * line.deductiblePercent / 100
                out.append(CSV.row([
                    i.isPurchaseItem ? "Purchase" : "Register",
                    line.rawValue,
                    Day.string(i.date),
                    i.account,
                    i.payee,
                    i.category,
                    i.memo,
                    "\(i.percent)",
                    "\(line.deductiblePercent)",
                    "\(Cents.decimal(i.cents))",
                    "\(Cents.decimal(ded))",
                    i.tags.joined(separator: ", "),
                    i.receiptFiles.joined(separator: "; "),
                ]))
            }
        }
        for i in report.needsLine {
            out.append(CSV.row([
                i.isPurchaseItem ? "Purchase" : "Register",
                "NEEDS LINE",
                Day.string(i.date),
                i.account,
                i.payee,
                i.category,
                i.memo,
                "\(i.percent)",
                "",
                "\(Cents.decimal(i.cents))",
                "",
                i.tags.joined(separator: ", "),
                i.receiptFiles.joined(separator: "; "),
            ]))
        }
        return out.joined(separator: "\n") + "\n"
    }

    private static func vehiclesCSV(report: ScheduleCReport) -> String {
        var out = [CSV.row(["Vehicle", "Method", "Business Miles", "Commuting Miles", "Other Miles", "Business Use %", "Line 9 Deduction", "Line 20a Lease"])]
        for v in report.vehicles {
            let other = max(0, v.totalTenths - v.businessTenths - v.commutingTenths)
            out.append(CSV.row([
                v.name,
                v.usesStandardRate ? "Standard mileage" : "Actual expenses",
                String(format: "%.1f", Double(v.businessTenths) / 10),
                String(format: "%.1f", Double(v.commutingTenths) / 10),
                String(format: "%.1f", Double(other) / 10),
                String(format: "%.1f%%", v.businessPercent * 100),
                "\(Cents.decimal(v.line9Cents))",
                "\(Cents.decimal(v.line20aCents))",
            ]))
        }
        return out.joined(separator: "\n") + "\n"
    }

    private static func assetsCSV(report: ScheduleCReport) -> String {
        var out = [CSV.row(["Asset", "Placed in Service", "Cost / Basis", "Method", "Depreciation (Line 13)"])]
        for a in report.assets {
            out.append(CSV.row([a.name, Day.string(a.placedInService), "\(Cents.decimal(a.costCents))", a.method, "\(Cents.decimal(a.cents))"]))
        }
        return out.joined(separator: "\n") + "\n"
    }

    private static func stateItemsCSV(business: String, range: ClosedRange<Date>, items: [StateTaggedItem]) -> String {
        var out = [CSV.row(["State / NY Tax Tagged Items", business, "\(Day.string(range.lowerBound)) – \(Day.string(range.upperBound))"]), ""]
        out.append(CSV.row(["Date", "Source", "Account", "Payee / Vendor", "Detail", "Business", "Tags", "Amount"]))
        for i in items {
            out.append(CSV.row([Day.string(i.date), i.source, i.account, i.payee, i.detail, i.business, i.tags.joined(separator: ", "), "\(Cents.decimal(i.cents))"]))
        }
        let total = items.reduce(0) { $0 + $1.cents }
        out.append(CSV.row(["", "", "", "", "Total", "", "", "\(Cents.decimal(total))"]))
        return out.joined(separator: "\n") + "\n"
    }

    /// Renders a clean, paginated US-Letter PDF summary for handing directly to an accountant.
    static func renderSummaryPDF(
        business: Business,
        report: ScheduleCReport,
        audit: TaxPrepAudit,
        stateItems: [StateTaggedItem],
        to url: URL
    ) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792) // US Letter
        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let margin: CGFloat = 44
        let contentWidth = mediaBox.width - margin * 2
        var y: CGFloat = 0

        func beginPage() {
            ctx.beginPDFPage(nil)
            y = mediaBox.height - margin
        }

        func endPage() {
            ctx.endPDFPage()
        }

        func ensureSpace(_ height: CGFloat) {
            if y - height < margin {
                endPage()
                beginPage()
            }
        }

        func drawText(_ text: String, x: CGFloat, yPos: CGFloat, width: CGFloat, font: NSFont, color: NSColor = .black, align: NSTextAlignment = .left) {
            let para = NSMutableParagraphStyle()
            para.alignment = align
            para.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: para]
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            (text as NSString).draw(in: CGRect(x: x, y: yPos, width: width, height: font.pointSize + 6), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }

        func drawLine(at yPos: CGFloat, color: NSColor = NSColor(white: 0.82, alpha: 1)) {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(0.5)
            ctx.move(to: CGPoint(x: margin, y: yPos))
            ctx.addLine(to: CGPoint(x: mediaBox.width - margin, y: yPos))
            ctx.strokePath()
        }

        func sectionHeader(_ title: String) {
            ensureSpace(34)
            y -= 10
            drawText(title, x: margin, yPos: y - 16, width: contentWidth, font: .boldSystemFont(ofSize: 12), color: .darkGray)
            y -= 20
            drawLine(at: y)
            y -= 6
        }

        func amountRow(_ left: String, _ amount: Int, bold: Bool = false) {
            ensureSpace(18)
            let font: NSFont = bold ? .boldSystemFont(ofSize: 10) : .systemFont(ofSize: 10)
            let mono: NSFont = .monospacedDigitSystemFont(ofSize: 10, weight: bold ? .bold : .regular)
            drawText(left, x: margin, yPos: y - 14, width: contentWidth - 110, font: font)
            drawText(Cents.string(amount), x: mediaBox.width - margin - 105, yPos: y - 14, width: 105, font: mono,
                     color: amount < 0 ? .systemRed : .black, align: .right)
            y -= 16
        }

        beginPage()

        // Title block
        drawText("Schedule C & Accountant Summary", x: margin, yPos: y - 22, width: contentWidth, font: .boldSystemFont(ofSize: 18))
        y -= 26
        var subtitle = "\(business.name)  ·  \(Day.string(report.range.lowerBound)) – \(Day.string(report.range.upperBound))"
        if let ein = business.ein, !ein.isEmpty { subtitle += "  ·  EIN \(ein)" }
        drawText(subtitle, x: margin, yPos: y - 14, width: contentWidth, font: .systemFont(ofSize: 11), color: .darkGray)
        y -= 20
        drawText("Prepared by MacMoney on \(Day.string(Day.today)). Organize records for review by a tax professional.",
                 x: margin, yPos: y - 12, width: contentWidth, font: .systemFont(ofSize: 8.5), color: .gray)
        y -= 18
        drawLine(at: y, color: .black)
        y -= 8

        // Part I — Income
        sectionHeader("Part I · Income")
        amountRow("Line 1 · Gross receipts or sales", report.cents(.grossReceipts))
        if report.cents(.returnsAllowances) != 0 {
            amountRow("Line 2 · Returns and allowances", report.cents(.returnsAllowances))
        }
        if report.costOfGoodsSold != 0 {
            amountRow("Line 4 · Cost of goods sold (Part III)", report.costOfGoodsSold)
        }
        if report.cents(.otherIncome) != 0 {
            amountRow("Line 6 · Other income", report.cents(.otherIncome))
        }
        amountRow("Line 7 · Gross income", report.grossIncome, bold: true)

        // Part II — Expenses
        sectionHeader("Part II · Expenses")
        for line in TaxLine.allCases where line.part == .expenses && line != .homeOffice && report.cents(line) != 0 {
            amountRow(line.label, report.cents(line))
        }
        amountRow("Line 28 · Total expenses", report.totalExpenses, bold: true)
        amountRow("Line 29 · Tentative profit (loss)", report.tentativeProfit)
        amountRow(TaxLine.homeOffice.label, report.cents(.homeOffice))
        amountRow("Line 31 · Net profit (loss)", report.netProfit, bold: true)

        // Part V — Other expenses
        if !report.otherExpenseBreakdown.isEmpty {
            sectionHeader("Part V · Other Expenses Breakdown")
            for item in report.otherExpenseBreakdown {
                amountRow(item.label, item.cents)
            }
        }

        // Vehicles
        if !report.vehicles.isEmpty {
            sectionHeader("Part IV · Vehicles & Mileage")
            for v in report.vehicles {
                let miles = String(format: "%.1f", Double(v.businessTenths) / 10)
                let method = v.usesStandardRate ? "Standard rate" : "Actual"
                amountRow("\(v.name) (\(method), \(miles) business mi, \(String(format: "%.0f%%", v.businessPercent * 100)))", v.line9Cents)
            }
        }

        // Home office
        if let h = report.homeOffice, h.isChosen {
            sectionHeader("Business Use of Home (Line 30)")
            let share = HomeOfficeWorksheet.percent(h.setup.businessShare)
            amountRow("\(h.setup.method.title): \(h.setup.officeSqFt.formatted()) of \(h.setup.totalSqFt.formatted()) sq ft (\(share))", h.line30Cents)
            if h.setup.method == .regular && h.regular.carryOperating + h.regular.carryDepreciation > 0 {
                amountRow("Carries to \(String(h.year + 1))", h.regular.carryOperating + h.regular.carryDepreciation)
            }
        }

        // Assets / Depreciation
        if !report.assets.isEmpty {
            sectionHeader("Assets & Depreciation (Line 13)")
            for a in report.assets {
                amountRow("\(a.name) (\(a.method), cost \(Cents.string(a.costCents)))", a.cents)
            }
        }

        // Tracked, not deducted
        let capital = report.lines[.capitalPurchase]?.cents ?? 0
        let nonDed = report.lines[.notDeductible]?.cents ?? 0
        if capital != 0 || nonDed != 0 {
            sectionHeader("Tracked, Not Deducted")
            if capital != 0 { amountRow("Equipment / asset purchases (for depreciation)", capital) }
            if nonDed != 0 { amountRow("Business, not deductible", nonDed) }
        }

        // State / NY Tax Tagged Items (separate from federal Schedule C)
        if !stateItems.isEmpty {
            sectionHeader("State / NY Tax Tagged Items (Tracked Separately)")
            let grouped = Dictionary(grouping: stateItems, by: { $0.tags.joined(separator: ", ") })
                .map { ($0.key, $0.value.count, $0.value.reduce(0) { $0 + $1.cents }) }
                .sorted { $0.0 < $1.0 }
            for g in grouped {
                amountRow("\(g.0) (\(g.1) items)", g.2)
            }
            amountRow("Total state-tagged items", stateItems.reduce(0) { $0 + $1.cents }, bold: true)
        }

        // Pre-Flight Audit Status
        sectionHeader("Pre-Flight Audit Status")
        if audit.findings.isEmpty {
            ensureSpace(18)
            drawText("All accuracy checks passed — no missing Schedule C lines, unreviewed items, or warnings.",
                     x: margin, yPos: y - 14, width: contentWidth, font: .systemFont(ofSize: 10), color: .darkGray)
            y -= 18
        } else {
            for f in audit.findings {
                let prefix = f.severity == .problem ? "[ACTION]" : (f.severity == .warning ? "[CHECK]" : "[NOTE]")
                amountRow("\(prefix) \(f.title) (\(f.count))", f.totalCents)
            }
        }

        endPage()
        ctx.closePDF()
    }

    private static func sanitize(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Business" : cleaned
    }
}
