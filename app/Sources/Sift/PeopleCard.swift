import SiftKit
import SwiftUI

/// Who was in the meeting. Opens a card with the event and everyone in it.
struct PeopleButton: View {
    let model: LibraryModel
    @State private var isOpen = false

    var body: some View {
        if let meeting = model.meeting, !meeting.people.isEmpty || meeting.eventLink != nil {
            Button(label(for: meeting.people), systemImage: "person.2") { isOpen.toggle() }
                .buttonStyle(QuietChipStyle())
                .help("See who was there")
                .dropdown(isPresented: $isOpen) {
                    PeopleCard(meeting: meeting, model: model) { isOpen = false }.tint(.sift)
                }
                .onChange(of: model.selection) { isOpen = false }
        }
    }

    private func label(for people: [Person]) -> String {
        switch people.count {
        case 0: "Event"
        case 1...2: people.map(\.name).formatted(.list(type: .and))
        default: "\(people.count) people"
        }
    }
}

private struct PeopleCard: View {
    let meeting: ArchivedMeeting
    let model: LibraryModel
    let close: () -> Void
    @State private var selected: Person?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let selected = meeting.people.first(where: { $0.key == selected?.key }) {
                PersonDetail(
                    person: selected, meetings: model.meetings(with: selected),
                    back: { self.selected = nil },
                    open: { folder in
                        close()
                        model.select(folder)
                    },
                    ask: {
                        close()
                        model.askAbout(selected)
                    },
                    rename: { model.rename(selected, to: $0) },
                    showAll: {
                        close()
                        model.showMeetings(with: selected)
                    })
            } else {
                event.padding(14)
                if !meeting.people.isEmpty {
                    Divider()
                    list
                }
            }
        }
        .frame(width: 300, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary) }
    }

    private var event: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(meeting.title).font(.headline).lineLimit(2)
            if let date = meeting.date {
                Text(date, format: .dateTime.weekday().month().day().hour().minute())
                    .foregroundStyle(.secondary)
            }
            if let location = meeting.location {
                Label(location, systemImage: "mappin.and.ellipse")
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if let link = meeting.eventLink.flatMap(URL.init(string:)) {
                Button {
                    NSWorkspace.shared.open(link)
                    close()
                } label: {
                    Label("Open in Google Calendar", systemImage: "calendar")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(CardButtonStyle())
                .padding(.top, 6)
            }
        }
        .font(.callout)
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(PeopleGroup.groups(of: meeting.people), id: \.name) { group in
                    if let name = group.name {
                        Text(name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 8)
                            .padding(.bottom, 2)
                    }
                    ForEach(group.people, id: \.key) { person in
                        Button { selected = person } label: {
                            HStack(spacing: 10) {
                                Avatar(person: person, size: 26)
                                Text(person.name).lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(CardRowStyle())
                    }
                }
            }
            .padding(6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(PeopleGroup.height(of: meeting.people), 340))
    }
}

private struct PersonDetail: View {
    let person: Person
    let meetings: [ArchivedMeeting]
    let back: () -> Void
    let open: (String) -> Void
    let ask: () -> Void
    let rename: (String) -> Void
    let showAll: () -> Void
    @State private var hasCopied = false
    @State private var isRenaming = false
    @State private var name = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Everyone", systemImage: "chevron.left", action: back)
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Avatar(person: person, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    if isRenaming { nameField } else { title }
                    if let email = person.email {
                        Text(email).font(.callout).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
            }
            HStack(spacing: 8) {
                if let email = person.email {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(email, forType: .string)
                        hasCopied = true
                    } label: {
                        Text(hasCopied ? "Copied" : "Copy Email").frame(maxWidth: .infinity)
                    }
                }
                Button(action: ask) { Text("Ask About Them").frame(maxWidth: .infinity) }
                    .help("Ask what you have discussed")
            }
            .buttonStyle(CardButtonStyle())
            VStack(alignment: .leading, spacing: 2) {
                Text(meetings.count == 1 ? "1 meeting together" : "\(meetings.count) meetings together")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)
                ForEach(meetings.prefix(6), id: \.folder) { meeting in
                    Button { open(meeting.folder) } label: {
                        HStack {
                            Text(meeting.title).lineLimit(1)
                            Spacer()
                            if let date = meeting.date {
                                Text(date, format: .dateTime.month().day())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.callout)
                    }
                    .buttonStyle(CardRowStyle())
                    .padding(.horizontal, -8)
                }
                if meetings.count > 6 {
                    Button("Show All", action: showAll)
                        .buttonStyle(.plain)
                        .font(.callout)
                        .foregroundStyle(.sift)
                        .padding(.top, 4)
                }
            }
        }
        .padding(14)
    }

    private var title: some View {
        HStack(spacing: 6) {
            Text(person.name).font(.headline).lineLimit(2)
            if person.email != nil {
                Button("Edit Name", systemImage: "pencil") {
                    name = person.name
                    isRenaming = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Change this name in every meeting")
            }
        }
    }

    private var nameField: some View {
        TextField("Full name", text: $name)
            .textFieldStyle(.roundedBorder)
            .focused($isNameFocused)
            .onSubmit {
                if name != person.name { rename(name) }
                isRenaming = false
            }
            .task { isNameFocused = true }
    }
}

private struct Avatar: View {
    let person: Person
    let size: CGFloat

    var body: some View {
        Text(String(person.name.prefix(1)).uppercased())
            .font(.system(size: size * 0.46, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hue: person.hue, saturation: 0.5, brightness: 0.58), in: .circle)
            .accessibilityHidden(true)
    }
}

private struct CardRowStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                .primary.opacity(configuration.isPressed ? 0.14 : isHovered ? 0.08 : 0),
                in: .rect(cornerRadius: 8)
            )
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

private struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.primary.opacity(configuration.isPressed ? 0.16 : 0.08), in: .capsule)
            .contentShape(.capsule)
    }
}

extension Person {
    var key: String { email ?? name.lowercased() }

    /// Finds only the meetings this person was in.
    var searchTerm: String { "@\(email ?? personHandle(name: name))" }

    var organization: String? { email?.split(separator: "@").last.map(String.init) }

    /// The same for this person in every meeting and every launch.
    var hue: Double {
        let sum = key.utf8.reduce(UInt32(17)) { ($0 &* 31) &+ UInt32($1) }
        return Double(sum % 360) / 360
    }

    /// Older meetings may have only a name, so a name is enough when either email is missing.
    func isSame(as other: Person) -> Bool {
        if let email, let otherEmail = other.email { return email == otherEmail }
        return name.caseInsensitiveCompare(other.name) == .orderedSame
    }
}

struct PeopleGroup {
    let name: String?
    let people: [Person]

    /// By organization, largest first, with people we have no address for at the end.
    static func groups(of people: [Person]) -> [PeopleGroup] {
        var seen: Set<String> = []
        let unique = people.filter { seen.insert($0.key).inserted }
        let named = Dictionary(grouping: unique.filter { $0.organization != nil }) { $0.organization }
            .map { PeopleGroup(name: $0, people: $1) }
            .sorted { ($1.people.count, $0.name ?? "") < ($0.people.count, $1.name ?? "") }
        let others = unique.filter { $0.organization == nil }
        guard !others.isEmpty else { return named }
        return named + [PeopleGroup(name: named.isEmpty ? nil : "No email address", people: others)]
    }

    static func height(of people: [Person]) -> CGFloat {
        groups(of: people).reduce(12) {
            $0 + CGFloat($1.people.count) * 38 + ($1.name == nil ? 0 : 27)
        }
    }
}
