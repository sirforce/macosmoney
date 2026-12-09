import Foundation
import SwiftData
import SwiftUI
import AppKit

/// Palette for tag pills, stored by stable string name so it stays CloudKit- and backup-safe.
enum TagColor: String, CaseIterable, Codable, Identifiable {
    case blue, purple, pink, red, orange, yellow, green, teal, indigo, gray

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var swiftUIColor: Color {
        switch self {
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .teal: .teal
        case .indigo: .indigo
        case .gray: .gray
        }
    }

    var nsColor: NSColor {
        switch self {
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .pink: .systemPink
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .teal: .systemTeal
        case .indigo: .systemIndigo
        case .gray: .systemGray
        }
    }

    /// Picks a distinct starting color when creating tags inline.
    static func next(count: Int) -> TagColor {
        let cycle: [TagColor] = [.blue, .teal, .purple, .orange, .green, .pink, .indigo, .red, .yellow, .gray]
        return cycle[count % cycle.count]
    }
}

/// A free-form label that can be attached to any number of purchase items and register transactions.
/// App-owned data: Money re-imports never touch it, and backups carry it automatically.
@Model
final class Tag {
    var uuid: UUID = UUID()
    var name: String = ""
    var colorName: String = TagColor.blue.rawValue
    var notes: String = ""
    var created: Date = Date()

    init(name: String, color: TagColor = .blue) {
        self.name = name
        self.colorName = color.rawValue
    }

    var color: TagColor {
        get { TagColor(rawValue: colorName) ?? .blue }
        set { colorName = newValue.rawValue }
    }
}

/// Newline-separated UUID storage for multi-tag links on `Entry` and `PurchaseItem`.
/// Stored as an optional string so older SQLite backups migrate automatically with zero risk.
enum TagCodec {
    static func decode(_ raw: String?) -> Set<UUID> {
        guard let raw, !raw.isEmpty else { return [] }
        return Set(raw.split(separator: "\n").compactMap { UUID(uuidString: String($0)) })
    }

    static func encode(_ ids: Set<UUID>) -> String? {
        guard !ids.isEmpty else { return nil }
        return ids.map(\.uuidString).sorted().joined(separator: "\n")
    }

    static func sortedTags(for ids: Set<UUID>, lookup: [UUID: Tag]) -> [Tag] {
        ids.compactMap { lookup[$0] }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func sortedNames(for ids: Set<UUID>, lookup: [UUID: Tag]) -> [String] {
        sortedTags(for: ids, lookup: lookup).map(\.name)
    }

    /// Sort key that orders tagged rows alphabetically by their sorted tag names.
    static func sortKey(for names: [String]) -> String {
        names.joined(separator: ", ")
    }

    /// Ascending comparator for tag columns: alphabetical by tag list, untagged rows at the bottom.
    static func compare(_ a: [String], _ b: [String]) -> Bool {
        switch (a.isEmpty, b.isEmpty) {
        case (true, true): return false
        case (true, false): return false
        case (false, true): return true
        case (false, false):
            return sortKey(for: a).localizedStandardCompare(sortKey(for: b)) == .orderedAscending
        }
    }
}

/// Multi-tag filter shared across Purchases, Registers, Find, Tag Transactions, Schedule C and P&L.
struct TagFilter: Equatable, Hashable {
    enum Mode: String, CaseIterable, Identifiable {
        case any = "Any"
        case all = "All"
        case untagged = "Untagged"
        var id: String { rawValue }
    }

    var mode: Mode = .any
    var tagIDs: Set<UUID> = []

    var isActive: Bool { mode == .untagged || !tagIDs.isEmpty }

    var label: String {
        switch mode {
        case .untagged: return "Untagged"
        case .any: return tagIDs.isEmpty ? "Tags" : "Tags (\(tagIDs.count))"
        case .all: return tagIDs.isEmpty ? "Tags" : "All \(tagIDs.count) tags"
        }
    }

    func matches(_ itemTags: Set<UUID>) -> Bool {
        guard isActive else { return true }
        switch mode {
        case .untagged: return itemTags.isEmpty
        case .any: return !itemTags.isDisjoint(with: tagIDs)
        case .all: return tagIDs.isSubset(of: itemTags)
        }
    }

    mutating func clear() {
        mode = .any
        tagIDs = []
    }
}

/// Create, rename, merge, and delete tags cleanly across both PurchaseItems and Entries.
enum TagStore {
    static func sorted(_ tags: [Tag]) -> [Tag] {
        tags.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func lookup(_ tags: [Tag]) -> [UUID: Tag] {
        Dictionary(tags.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Finds an existing tag by case-insensitive name, or creates a new one.
    @MainActor
    @discardableResult
    static func findOrCreate(named raw: String, color: TagColor? = nil, in context: ModelContext) -> Tag? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let all = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
        if let existing = all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return existing
        }
        let tag = Tag(name: name, color: color ?? TagColor.next(count: all.count))
        context.insert(tag)
        try? context.save()
        return tag
    }

    /// Moves every reference to `source` onto `destination`, then deletes `source`.
    @MainActor
    static func merge(_ source: Tag, into destination: Tag, in context: ModelContext) {
        guard source.uuid != destination.uuid else { return }
        let fromID = source.uuid, toID = destination.uuid
        let entries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.tagUUIDs != nil }))) ?? []
        for e in entries where e.tags.contains(fromID) {
            var set = e.tags
            set.remove(fromID)
            set.insert(toID)
            e.tags = set
        }
        let items = (try? context.fetch(FetchDescriptor<PurchaseItem>(predicate: #Predicate { $0.tagUUIDs != nil }))) ?? []
        for item in items where item.tags.contains(fromID) {
            var set = item.tags
            set.remove(fromID)
            set.insert(toID)
            item.tags = set
        }
        if destination.notes.isEmpty && !source.notes.isEmpty {
            destination.notes = source.notes
        }
        context.delete(source)
        try? context.save()
    }

    /// Removes `tag` from every Entry and PurchaseItem, then deletes `tag`.
    @MainActor
    static func delete(_ tag: Tag, in context: ModelContext) {
        let id = tag.uuid
        let entries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.tagUUIDs != nil }))) ?? []
        for e in entries where e.tags.contains(id) {
            var set = e.tags
            set.remove(id)
            e.tags = set
        }
        let items = (try? context.fetch(FetchDescriptor<PurchaseItem>(predicate: #Predicate { $0.tagUUIDs != nil }))) ?? []
        for item in items where item.tags.contains(id) {
            var set = item.tags
            set.remove(id)
            item.tags = set
        }
        context.delete(tag)
        try? context.save()
    }
}
