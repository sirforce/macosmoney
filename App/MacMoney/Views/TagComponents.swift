import SwiftUI
import SwiftData
import AppKit

/// Compact colored tag badge used in detail panels, forms, and reports.
struct TagPillView: View {
    let name: String
    let color: TagColor
    var isMixed: Bool = false
    var onTap: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color.swiftUIColor)
                .frame(width: 6, height: 6)
            Text(name)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            if isMixed {
                Text("(some)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove “\(name)” from selected")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.swiftUIColor.opacity(isMixed ? 0.08 : 0.16), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(color.swiftUIColor.opacity(isMixed ? 0.5 : 0.4),
                              style: StrokeStyle(lineWidth: 0.75, dash: isMixed ? [3, 2] : []))
        )
        .contentShape(Capsule())
        .onTapGesture { onTap?() }
    }
}

/// Wraps tag pills neatly across lines.
struct TagFlowLayout: Layout {
    var spacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > limit {
                widest = max(widest, max(0, x - spacing))
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        widest = max(widest, max(0, x - spacing))
        return CGSize(width: limit.isFinite ? limit : widest, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// Token/chip tag editor with type-to-filter suggestions, inline removal, and instant creation of new tags.
/// Works for both single items and multi-selection (showing partially-assigned tags with a dashed border).
struct TagTokenEditor: View {
    @Environment(\.modelContext) private var context
    @Query private var allTags: [Tag]

    let currentSets: [Set<UUID>]
    let onAdd: (UUID) -> Void
    let onRemove: (UUID) -> Void

    @State private var input = ""
    @FocusState private var isFocused: Bool

    init(tags: Binding<Set<UUID>>) {
        self.currentSets = [tags.wrappedValue]
        self.onAdd = { id in
            var next = tags.wrappedValue
            next.insert(id)
            tags.wrappedValue = next
        }
        self.onRemove = { id in
            var next = tags.wrappedValue
            next.remove(id)
            tags.wrappedValue = next
        }
    }

    init(currentSets: [Set<UUID>], onAdd: @escaping (UUID) -> Void, onRemove: @escaping (UUID) -> Void) {
        self.currentSets = currentSets
        self.onAdd = onAdd
        self.onRemove = onRemove
    }

    private var sortedAll: [Tag] { TagStore.sorted(allTags) }
    private var lookup: [UUID: Tag] { TagStore.lookup(allTags) }

    private var presentIDs: Set<UUID> {
        currentSets.reduce(into: Set<UUID>()) { $0.formUnion($1) }
    }

    private var commonIDs: Set<UUID> {
        guard let first = currentSets.first else { return [] }
        return currentSets.dropFirst().reduce(first) { $0.intersection($1) }
    }

    private var assignedTags: [Tag] {
        TagCodec.sortedTags(for: presentIDs, lookup: lookup)
    }

    private var trimmedInput: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var suggestions: [Tag] {
        let q = trimmedInput.lowercased()
        return sortedAll.filter { tag in
            !commonIDs.contains(tag.uuid) && (q.isEmpty || tag.name.lowercased().contains(q))
        }
    }

    private var exactMatch: Tag? {
        guard !trimmedInput.isEmpty else { return nil }
        return sortedAll.first { $0.name.caseInsensitiveCompare(trimmedInput) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !assignedTags.isEmpty {
                TagFlowLayout(spacing: 5) {
                    ForEach(assignedTags, id: \.uuid) { tag in
                        let mixed = !commonIDs.contains(tag.uuid)
                        TagPillView(
                            name: tag.name,
                            color: tag.color,
                            isMixed: mixed,
                            onTap: mixed ? { onAdd(tag.uuid) } : nil,
                            onRemove: { onRemove(tag.uuid) }
                        )
                        .help(mixed ? "Click pill to apply “\(tag.name)” to all selected, or × to remove" : "Click × to remove “\(tag.name)”")
                    }
                }
            } else {
                Text("No tags assigned")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                TextField("Tag", text: $input, prompt: Text("Type a tag to add or create…"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .focused($isFocused)
                    .onSubmit { commitInput() }
                Button(exactMatch == nil && !trimmedInput.isEmpty ? "Create & Add" : "Add") {
                    commitInput()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(trimmedInput.isEmpty)
            }

            let shown = Array(suggestions.prefix(10))
            if !shown.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(trimmedInput.isEmpty ? "Available tags (click to add):" : "Matching tags:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TagFlowLayout(spacing: 4) {
                        ForEach(shown, id: \.uuid) { tag in
                            Button {
                                onAdd(tag.uuid)
                                input = ""
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(.secondary)
                                    Circle().fill(tag.color.swiftUIColor).frame(width: 6, height: 6)
                                    Text(tag.name).font(.caption)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(.quaternary.opacity(0.6), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func commitInput() {
        guard !trimmedInput.isEmpty else { return }
        if let tag = TagStore.findOrCreate(named: trimmedInput, in: context) {
            onAdd(tag.uuid)
        }
        input = ""
    }
}

/// Modal sheet to create a brand-new tag (with chosen color & optional notes) and immediately attach
/// it to the currently selected item(s) or transaction(s).
struct NewTagSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allTags: [Tag]

    var title: String = "New Tag"
    var confirmLabel: String = "Create"
    var subtitle: String? = nil
    var onCreated: (Tag) -> Void = { _ in }

    @State private var name = ""
    @State private var color: TagColor = .blue
    @State private var notes = ""
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var existingMatch: Tag? {
        guard !trimmed.isEmpty else { return nil }
        return allTags.first { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())
            if let subtitle {
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            TextField("Tag name", text: $name)
                .focused($focused)
                .onSubmit { save() }
            if let existing = existingMatch {
                Label("Tag “\(existing.name)” already exists — will apply it.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text("Color").foregroundStyle(.secondary)
                ForEach(TagColor.allCases) { c in
                    Circle()
                        .fill(c.swiftUIColor)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(.primary, lineWidth: color == c ? 2 : 0))
                        .onTapGesture { color = c }
                        .help(c.label)
                }
            }
            TextField("Notes (optional)", text: $notes)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(existingMatch != nil ? "Apply Existing" : confirmLabel) { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            color = TagColor.next(count: allTags.count)
            focused = true
        }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        if let tag = TagStore.findOrCreate(named: trimmed, color: color, in: context) {
            if !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && tag.notes.isEmpty {
                tag.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                try? context.save()
            }
            onCreated(tag)
        }
        dismiss()
    }
}

/// Toolbar/filter bar popover button for multi-tag filtering (Any / All / Untagged).
struct TagFilterButton: View {
    @Query private var allTags: [Tag]
    @Binding var filter: TagFilter
    @State private var open = false
    @State private var search = ""

    private var sortedAll: [Tag] { TagStore.sorted(allTags) }
    private var visibleTags: [Tag] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? sortedAll : sortedAll.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        Button { open.toggle() } label: {
            Label(filter.label, systemImage: filter.isActive ? "tag.fill" : "tag")
                .foregroundStyle(filter.isActive ? Color.accentColor : .primary)
        }
        .help("Filter by tags (Match Any, Match All, or Untagged)")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Filter by Tags").font(.headline)
                    Spacer()
                    if filter.isActive {
                        Button("Clear") { filter.clear() }
                            .buttonStyle(.link)
                            .font(.callout)
                    }
                }
                Picker("Match", selection: $filter.mode) {
                    ForEach(TagFilter.Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if filter.mode == .untagged {
                    Text("Showing only items with no tags.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else if sortedAll.isEmpty {
                    Text("No tags yet. Create tags from the Tags sidebar page or any item's Tags button.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 6)
                } else {
                    if sortedAll.count > 6 {
                        TextField("Search tags", text: $search)
                            .textFieldStyle(.roundedBorder)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(visibleTags, id: \.uuid) { tag in
                                Toggle(isOn: Binding(
                                    get: { filter.tagIDs.contains(tag.uuid) },
                                    set: { on in
                                        if on { filter.tagIDs.insert(tag.uuid) } else { filter.tagIDs.remove(tag.uuid) }
                                    })) {
                                        HStack(spacing: 6) {
                                            Circle().fill(tag.color.swiftUIColor).frame(width: 8, height: 8)
                                            Text(tag.name)
                                        }
                                    }
                                    .toggleStyle(.checkbox)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                }
            }
            .padding(14)
            .frame(width: 260)
        }
    }
}

/// Fast popover to add, create, or remove tags on 1 or more selected items/transactions.
/// Triggered by the `T` shortcut or `Tags` button in Purchases, Tag Transactions, Registers, and TagsView.
struct QuickTagPopover: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allTags: [Tag]

    let count: Int
    let currentSets: [Set<UUID>]
    let onToggle: (UUID, Bool) -> Void
    var onClearAll: (() -> Void)? = nil

    @State private var query = ""
    @State private var newColor: TagColor = .blue
    @FocusState private var focused: Bool

    private var sortedAll: [Tag] { TagStore.sorted(allTags) }
    private var lookup: [UUID: Tag] { TagStore.lookup(allTags) }
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var filtered: [Tag] {
        let q = trimmed.lowercased()
        return q.isEmpty ? sortedAll : sortedAll.filter { $0.name.lowercased().contains(q) }
    }
    private var exactMatch: Tag? {
        guard !trimmed.isEmpty else { return nil }
        return sortedAll.first { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }
    private var appliedTags: [Tag] {
        let ids = currentSets.reduce(into: Set<UUID>()) { $0.formUnion($1) }
        return TagCodec.sortedTags(for: ids, lookup: lookup)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Tags for \(count == 1 ? "Selected Item" : "\(count) Selected Items")", systemImage: "tag").font(.headline)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }

            if !appliedTags.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Assigned (click × to remove)").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if let onClearAll {
                            Button("Remove All") { onClearAll() }
                                .buttonStyle(.link)
                                .font(.caption)
                        }
                    }
                    TagFlowLayout(spacing: 4) {
                        ForEach(appliedTags, id: \.uuid) { tag in
                            let st = state(for: tag.uuid)
                            TagPillView(
                                name: tag.name,
                                color: tag.color,
                                isMixed: st == .mixed,
                                onTap: st == .mixed ? { onToggle(tag.uuid, true) } : nil,
                                onRemove: { onToggle(tag.uuid, false) }
                            )
                        }
                    }
                }
                Divider()
            }

            HStack(spacing: 6) {
                TextField("Find or create new tag…", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { submit() }
                Button(exactMatch == nil && !trimmed.isEmpty ? "Create & Add" : "Apply") {
                    submit()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(trimmed.isEmpty)
            }

            if !trimmed.isEmpty && exactMatch == nil {
                HStack(spacing: 6) {
                    Text("Color:").font(.caption).foregroundStyle(.secondary)
                    ForEach(TagColor.allCases) { c in
                        Circle()
                            .fill(c.swiftUIColor)
                            .frame(width: 13, height: 13)
                            .overlay(Circle().strokeBorder(.primary, lineWidth: newColor == c ? 1.5 : 0))
                            .onTapGesture { newColor = c }
                            .help(c.label)
                    }
                }
            }

            if !filtered.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(filtered, id: \.uuid) { tag in
                            let st = state(for: tag.uuid)
                            Button {
                                onToggle(tag.uuid, st != .on)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: st == .on ? "checkmark.square.fill" : (st == .mixed ? "minus.square.fill" : "square"))
                                        .foregroundStyle(st == .off ? Color.secondary : Color.accentColor)
                                    Circle().fill(tag.color.swiftUIColor).frame(width: 8, height: 8)
                                    Text(tag.name)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 220)
            } else if trimmed.isEmpty {
                Text("Type a name above and press Return to create your first tag.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            newColor = TagColor.next(count: allTags.count)
            focused = true
        }
    }

    private func state(for id: UUID) -> NSControl.StateValue {
        let hits = currentSets.filter { $0.contains(id) }.count
        if hits == 0 { return .off }
        return hits == currentSets.count ? .on : .mixed
    }

    private func submit() {
        guard !trimmed.isEmpty else { return }
        if let exact = exactMatch {
            onToggle(exact.uuid, state(for: exact.uuid) != .on)
        } else if let created = TagStore.findOrCreate(named: trimmed, color: newColor, in: context) {
            onToggle(created.uuid, true)
            newColor = TagColor.next(count: allTags.count + 1)
        }
        query = ""
    }
}

/// Builds right-click `Tags ▸` submenus with native checkmarks (on / mixed / off),
/// `"New Tag…"` creation for selected items, and `"Clear All Tags"`.
enum TagMenuBuilder {
    static func submenu(
        allTags: [Tag],
        currentSets: [Set<UUID>],
        onToggle: @escaping (UUID, Bool) -> Void,
        onNewTag: (() -> Void)? = nil,
        onClearAll: (() -> Void)? = nil
    ) -> FastMenuItem {
        let sorted = TagStore.sorted(allTags)
        var items: [FastMenuItem] = []
        if let onNewTag {
            items.append(.button("New Tag…", onNewTag))
            if !sorted.isEmpty { items.append(.separator) }
        }
        for tag in sorted {
            let hits = currentSets.filter { $0.contains(tag.uuid) }.count
            let state: NSControl.StateValue = hits == 0 ? .off : (hits == currentSets.count ? .on : .mixed)
            items.append(.button(tag.name, state: state) {
                onToggle(tag.uuid, state != .on)
            })
        }
        if items.isEmpty {
            items.append(.button("No tags yet", enabled: false) {})
        }
        if let onClearAll, currentSets.contains(where: { !$0.isEmpty }) {
            items.append(.separator)
            items.append(.button("Clear All Tags", onClearAll))
        }
        return .submenu("Tags", items)
    }

    static func pills(for ids: Set<UUID>, lookup: [UUID: Tag]) -> [FastTagPill] {
        TagCodec.sortedTags(for: ids, lookup: lookup).map { FastTagPill(name: $0.name, color: $0.color.nsColor) }
    }

    static func pills(for ids: Set<UUID>, info: [UUID: (name: String, color: TagColor)]) -> [FastTagPill] {
        ids.compactMap { info[$0] }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { FastTagPill(name: $0.name, color: $0.color.nsColor) }
    }
}
