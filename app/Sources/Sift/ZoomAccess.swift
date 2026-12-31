import SiftKit
import SwiftUI

extension View {
    /// Notices when Sift is allowed to read names from Zoom, which macOS doesn't announce.
    func watchesZoomAccess(_ isAllowed: Binding<Bool>) -> some View {
        task {
            while !isAllowed.wrappedValue, (try? await Task.sleep(for: .seconds(2))) != nil {
                isAllowed.wrappedValue = ZoomPeople.isAllowed
            }
        }
    }
}

/// Offers, during a Zoom call, to show who is talking.
struct ZoomAccessOffer: View {
    @AppStorage("declinedZoomNames") private var isDeclined = false
    @State private var isAllowed = ZoomPeople.isAllowed

    var body: some View {
        if !isAllowed && !isDeclined {
            VStack(alignment: .leading, spacing: 8) {
                Text("Sift can use Zoom's names for the people talking. macOS calls this Accessibility access.")
                    .font(.brand(.callout))
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Allow…") { ZoomPeople.askForAccess() }
                    Button("Not Now") { isDeclined = true }.buttonStyle(.borderless)
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(.bar)
            .watchesZoomAccess($isAllowed)
        }
    }
}
