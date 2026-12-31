import SwiftUI

/// A group of settings drawn as flat rows with hairlines between them, under a heading.
struct SettingsGroup<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title).font(.headline).padding(.bottom, 4)
            }
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row.padding(.vertical, 13)
                    if row.id != rows.last?.id { Divider() }
                }
            }
        }
    }
}

/// A label on the left, with anything after its first line shown quieter beneath, and the control on the right.
struct SettingsRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Group(subviews: configuration.label) { lines in
                    ForEach(lines) { line in
                        if line.id == lines.first?.id {
                            line
                        } else {
                            line.font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            configuration.content
        }
    }
}

/// A switch on the right of its row, like every other control.
struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent {
            Toggle("", isOn: configuration.$isOn).labelsHidden().toggleStyle(.switch)
        } label: {
            configuration.label
        }
    }
}

/// A quiet, neutral button, so the accent color is left for switches and the main action.
struct SettingsButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                .quaternary.opacity(configuration.isPressed ? 1 : 0.7),
                in: RoundedRectangle(cornerRadius: 7))
            .foregroundStyle(.primary)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: 7))
    }
}

extension View {
    /// Lays out a settings pane: flat rows, switches on the right, room to breathe.
    func settingsPane() -> some View {
        labeledContentStyle(SettingsRowStyle())
            .toggleStyle(SettingsToggleStyle())
            .buttonStyle(SettingsButtonStyle())
    }
}
