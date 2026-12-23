import SiftKit
import SwiftUI

/// A meeting's tags. Choosing one filters the library to it.
struct TagBar: View {
    let model: LibraryModel
    @State private var isAdding = false

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(model.meeting?.tags ?? [], id: \.self) { tag in
                TagChip(
                    tag: tag, show: { model.query = "#\(tag)" }, remove: { model.removeTag(tag) })
            }
            Button("Add Tag", systemImage: "plus") { isAdding = true }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 4)
                .popover(isPresented: $isAdding, arrowEdge: .bottom) {
                    TagField(model: model) { isAdding = false }
                }
            if model.isSuggestingTags {
                ProgressView().controlSize(.mini).padding(.vertical, 4)
                    .accessibilityLabel("Claude is choosing tags")
            } else if model.meeting?.tags.isEmpty == true {
                Button("Ask Claude for Tags", action: model.suggestTags)
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TagChip: View {
    let tag: String
    let show: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: show) { Text(tag) }
                .help("Show every meeting tagged \(tag)")
            Button("Remove \(tag)", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary)
                .help("Remove this tag")
        }
        .buttonStyle(.plain)
        .font(.caption)
        .padding(.leading, 9)
        .padding(.trailing, 7)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.7), in: .capsule)
    }
}

private struct TagField: View {
    let model: LibraryModel
    let close: () -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Tag", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit { add(text) }
            ForEach(matches, id: \.self) { tag in
                Button { add(tag) } label: {
                    Text(tag).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 200)
        .onAppear { isFocused = true }
    }

    private var matches: [String] {
        let used = model.meeting?.tags ?? []
        let typed = text.trimmingCharacters(in: ["#", " "]).lowercased()
        return Array(
            model.allTags.filter { !used.contains($0) && (typed.isEmpty || $0.contains(typed)) }
                .prefix(6))
    }

    private func add(_ tag: String) {
        model.addTag(tag)
        close()
    }
}

struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, within: proposal.width ?? .infinity)
        return CGSize(
            width: rows.map(\.width).max() ?? 0,
            height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for row in arrange(subviews, within: bounds.width) {
            for (index, x) in row.items {
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y + row.height / 2),
                    anchor: .leading, proposal: .unspecified)
            }
        }
    }

    private struct Row {
        var items: [(Int, CGFloat)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, within width: CGFloat) -> [Row] {
        var rows = [Row()]
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let last = rows[rows.count - 1]
            if !last.items.isEmpty && last.width + spacing + size.width > width {
                rows.append(Row(y: last.y + last.height + spacing))
            }
            let i = rows.count - 1
            let x = rows[i].items.isEmpty ? 0 : rows[i].width + spacing
            rows[i].items.append((index, x))
            rows[i].width = x + size.width
            rows[i].height = max(rows[i].height, size.height)
        }
        return rows
    }
}
