import SiftKit
import SwiftUI

/// A meeting's tags. Choosing one filters the library to it.
struct TagBar: View {
    let model: LibraryModel
    @State private var isAdding = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var tags: [String] { model.meeting?.tags ?? [] }

    var body: some View {
        FlowLayout(spacing: 6) {
            PeopleButton(model: model).padding(.trailing, 10)
            ForEach(tags, id: \.self) { tag in
                TagChip(
                    tag: tag, show: { model.query = "#\(tag)" }, remove: { model.removeTag(tag) })
            }
            if isAdding {
                field
                ForEach(matches, id: \.self) { tag in
                    Button(tag) { add(tag) }
                        .buttonStyle(QuietChipStyle())
                        .accessibilityLabel("Add \(tag)")
                }
            } else {
                Button("Add Tag", systemImage: "plus") { isAdding = true }
                    .buttonStyle(QuietChipStyle(showsTitle: tags.isEmpty))
                    .help("Add a tag")
                if model.isSuggestingTags {
                    ProgressView().controlSize(.mini).padding(.vertical, 4)
                        .accessibilityLabel("\(model.provider.name) is choosing tags")
                } else if tags.isEmpty {
                    Button("Ask \(model.provider.name)", action: model.suggestTags)
                        .buttonStyle(QuietChipStyle())
                        .help("Let \(model.provider.name) choose tags for this meeting")
                }
            }
        }
        .reportsAccessoryWidth()
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: model.selection) { close() }
    }

    private var field: some View {
        Text(text.isEmpty ? "New tag" : text)
            .opacity(0)
            .padding(.trailing, 2)
            .overlay(alignment: .leading) {
                TextField("New tag", text: $text)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onSubmit { text.isEmpty ? close() : add(text) }
                    .onExitCommand(perform: close)
                    .onChange(of: text) { if text.hasSuffix(",") { add(String(text.dropLast())) } }
                    .onChange(of: isFocused) { if !isFocused { finish() } }
                    .task { isFocused = true }
            }
            .lineLimit(1)
            .chip()
            .background(.quaternary.opacity(0.7), in: .capsule)
            .overlay { Capsule().strokeBorder(.sift.opacity(0.7)) }
    }

    private var matches: [String] {
        let typed = text.trimmingCharacters(in: ["#", " "]).lowercased()
        return Array(
            model.allTags.filter { !tags.contains($0) && (typed.isEmpty || $0.contains(typed)) }
                .prefix(5))
    }

    private func add(_ tag: String) {
        text = ""
        model.addTag(tag)
    }

    private func finish() {
        if !text.isEmpty { add(text) }
        close()
    }

    private func close() {
        text = ""
        isAdding = false
    }
}

/// How far across the notes the row under the title reaches.
struct AccessoryWidth: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

extension View {
    func reportsAccessoryWidth() -> some View {
        background {
            GeometryReader { Color.clear.preference(key: AccessoryWidth.self, value: $0.size.width) }
        }
    }

    fileprivate func chip() -> some View {
        font(.brand(.body, .medium)).padding(.horizontal, 11).frame(height: 26)
    }
}

private struct QuietChipStyle: ButtonStyle {
    var showsTitle = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(TightLabelStyle(showsTitle: showsTitle))
            .foregroundStyle(.secondary)
            .chip()
            .overlay { Capsule().strokeBorder(.quaternary) }
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct TightLabelStyle: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            if showsTitle { configuration.title }
        }
    }
}

private struct TagChip: View {
    let tag: String
    let show: () -> Void
    let remove: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: show) {
            Text(tag).chip().background(Color(nsColor: .siftTag), in: .capsule)
        }
        .help("Show every meeting tagged \(tag)")
        .overlay(alignment: .trailing) {
            Button("Remove \(tag)", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .font(.system(size: 8, weight: .bold))
                .frame(width: 18, height: 18)
                .background(Color(nsColor: .siftButter), in: .circle)
                .contentShape(.circle)
                .padding(.trailing, 4)
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
                .help("Remove this tag")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color(nsColor: .siftNavy))
        .onHover { isHovered = $0 }
        .contextMenu { Button("Remove Tag", action: remove) }
    }
}

struct FlowLayout: Layout {
    let spacing: CGFloat
    var lineSpacing: CGFloat?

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
                rows.append(Row(y: last.y + last.height + (lineSpacing ?? spacing)))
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
