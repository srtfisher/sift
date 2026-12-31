import SiftKit
import SwiftUI

/// What goes under a meeting's title: when it was, how long, where, and who was there.
struct MeetingDetails: View {
    let model: LibraryModel
    var showsTags = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            FlowLayout(spacing: 20, lineSpacing: 6) {
                if let date = model.meeting?.date {
                    fact(date.formatted(date: .complete, time: .shortened), symbol: "calendar")
                }
                if let minutes = model.minutes {
                    fact(MenuBarLabel.length(minutes, .abbreviated), symbol: "clock")
                        .accessibilityLabel("Lasted \(MenuBarLabel.length(minutes, .wide))")
                }
                if let app = model.meeting?.app { fact(app, symbol: "video") }
            }
            .reportsAccessoryWidth()
            if showsTags { TagBar(model: model) } else { PeopleButton(model: model) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .branded()
    }

    private func fact(_ text: String, symbol: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text).lineLimit(1)
        }
        .font(.brand(size: 14))
        .foregroundStyle(.secondary)
    }
}
