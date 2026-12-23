import SwiftUI

/// Marks a meeting in the sidebar. The colors repeat what the row says to VoiceOver.
struct MeetingDot: View {
    enum Kind { case selected, open, plain, writing }

    let kind: Kind
    var isArriving = false
    @State private var isHidden = false

    var body: some View {
        Group {
            switch kind {
            case .selected: Circle().fill(Color(nsColor: .siftTomato)).frame(width: 12)
            case .open: Circle().fill(Color(nsColor: .siftButter))
                .strokeBorder(Color(nsColor: .siftButterEdge)).frame(width: 10)
            case .plain: Circle().fill(Color(nsColor: .siftDot)).frame(width: 8)
            case .writing:
                Circle().strokeBorder(Color(nsColor: .siftButterEdge), lineWidth: 2).frame(width: 11)
            }
        }
        .frame(width: 12, height: 12)
        .scaleEffect(isHidden ? 0 : 1)
        .task(id: isArriving) {
            isHidden = isArriving
            guard isArriving else { return }
            try? await Task.sleep(for: .seconds(ArrivalPath.duration - 0.3))
            withAnimation(.spring(duration: 0.4, bounce: 0.5)) { isHidden = false }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func marked(by dot: MeetingDot) -> some View {
        HStack(spacing: 9) {
            dot
            self
        }
    }
}
