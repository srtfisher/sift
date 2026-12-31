import SiftKit
import SwiftUI

/// Who was in the meeting. Opens a card with the event and everyone in it.
struct PeopleButton: View {
    let model: LibraryModel
    @State private var isOpen = false

    var body: some View {
        if let meeting = model.meeting, !meeting.people.isEmpty || meeting.eventLink != nil {
            let colors = AvatarColors(people: meeting.people, owner: model.ownerName)
            Button { isOpen.toggle() } label: {
                HStack(spacing: 9) {
                    if !meeting.people.isEmpty {
                        HStack(spacing: -6) {
                            ForEach(meeting.people.unique.prefix(4), id: \.key) { person in
                                Avatar(person: person, size: 28, colors: colors)
                                    .background { Circle().fill(Color(nsColor: .siftPaper)).padding(-2) }
                            }
                        }
                    }
                    Text(label(for: meeting.people.unique))
                        .font(.brand(size: 14, .medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color(nsColor: .siftTitle))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("See who was there")
            .dropdown(isPresented: $isOpen) {
                PeopleCard(meeting: meeting, model: model, colors: colors) { isOpen = false }
                    .branded()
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
    let colors: AvatarColors
    let close: () -> Void
    @State private var selected: Person?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let selected = meeting.people.first(where: { $0.key == selected?.key }) {
                PersonDetail(
                    person: selected, colors: colors, meetings: model.meetings(with: selected),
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
            Text(meeting.title).font(.brand(.headline)).lineLimit(2)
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
        .font(.brand(.callout))
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(PeopleGroup.groups(of: meeting.people), id: \.name) { group in
                    if let name = group.name {
                        Text(name)
                            .font(.brand(.caption1, .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 8)
                            .padding(.bottom, 2)
                    }
                    ForEach(group.people, id: \.key) { person in
                        Button { selected = person } label: {
                            HStack(spacing: 10) {
                                Avatar(person: person, size: 28, colors: colors)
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
    let colors: AvatarColors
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
                .font(.brand(.callout))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Avatar(person: person, size: 44, colors: colors)
                VStack(alignment: .leading, spacing: 2) {
                    if isRenaming { nameField } else { title }
                    if let email = person.email {
                        Text(email).font(.brand(.callout)).foregroundStyle(.secondary)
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
                    .font(.brand(.caption1, .medium))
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
                        .font(.brand(.callout))
                    }
                    .buttonStyle(CardRowStyle())
                    .padding(.horizontal, -8)
                }
                if meetings.count > 6 {
                    Button("Show All", action: showAll)
                        .buttonStyle(.plain)
                        .font(.brand(.callout))
                        .foregroundStyle(.sift)
                        .padding(.top, 4)
                }
            }
        }
        .padding(14)
    }

    private var title: some View {
        HStack(spacing: 6) {
            Text(person.name).font(.brand(.headline)).lineLimit(2)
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
    let colors: AvatarColors

    var body: some View {
        Text(person.initials)
            .font(.brand(size: size * 0.38, .semibold))
            .foregroundStyle(Color(nsColor: colors.isOwner(person) ? .siftPaper : .siftNavy))
            .lineLimit(1)
            .frame(width: size, height: size)
            .background(Color(nsColor: colors[person]), in: .circle)
            .accessibilityHidden(true)
    }
}

/// Gives everyone in a meeting a color. People keep theirs from one meeting to the next, unless
/// someone else in the meeting already has it.
struct AvatarColors {
    static let palette = [0xFFC4B6, 0xB9E0D7, 0xDCD3F9, 0xC3DAF5, 0xF8CBDD].map(NSColor.init(hex:))
    private var indexes: [String: Int] = [:]
    private var ownerKey: String?

    init(people: [Person], owner: String) {
        let count = Self.palette.count
        ownerKey = people.first { isSamePerson(a: $0.name, b: owner) }?.key
        var free = Set(0..<count)
        for person in people.unique where person.key != ownerKey {
            if free.isEmpty { free = Set(0..<count) }
            let first = person.hash % count
            let index = (first..<first + count).map { $0 % count }.first(where: free.contains)
            indexes[person.key] = index
            index.map { _ = free.remove($0) }
        }
    }

    func isOwner(_ person: Person) -> Bool { person.key == ownerKey }

    subscript(person: Person) -> NSColor {
        isOwner(person) ? .siftDot : Self.palette[indexes[person.key] ?? 0]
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
            .font(.brand(.callout, .medium))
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

    var initials: String {
        let words = name.split(separator: " ")
        let ends = words.count > 1 ? [words[0], words[words.count - 1]] : Array(words)
        return ends.compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    /// The same for this person in every meeting and every launch.
    fileprivate var hash: Int {
        Int(key.utf8.reduce(UInt32(17)) { ($0 &* 31) &+ UInt32($1) })
    }

    /// Older meetings may have only a name, so a name is enough when either email is missing.
    func isSame(as other: Person) -> Bool {
        if let email, let otherEmail = other.email { return email == otherEmail }
        return name.caseInsensitiveCompare(other.name) == .orderedSame
    }
}

extension [Person] {
    var unique: [Person] {
        var seen: Set<String> = []
        return filter { seen.insert($0.key).inserted }
    }
}

struct PeopleGroup {
    let name: String?
    let people: [Person]

    /// By organization, largest first, with people we have no address for at the end.
    static func groups(of people: [Person]) -> [PeopleGroup] {
        let unique = people.unique
        let named = Dictionary(grouping: unique.filter { $0.organization != nil }) { $0.organization }
            .map { PeopleGroup(name: $0, people: $1) }
            .sorted { ($1.people.count, $0.name ?? "") < ($0.people.count, $1.name ?? "") }
        let others = unique.filter { $0.organization == nil }
        guard !others.isEmpty else { return named }
        return named + [PeopleGroup(name: named.isEmpty ? nil : "No email address", people: others)]
    }

    static func height(of people: [Person]) -> CGFloat {
        groups(of: people).reduce(12) {
            $0 + CGFloat($1.people.count) * 40 + ($1.name == nil ? 0 : 27)
        }
    }
}
