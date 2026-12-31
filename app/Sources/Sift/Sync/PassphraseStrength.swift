import SwiftUI

/// A rough guide to how hard a passphrase is to guess, from its length and variety.
/// It advises and never blocks: the choice is the owner's.
enum PassphraseStrength: Int, CaseIterable {
    case weak = 1, fair, good, strong

    static let minimumLength = 4

    init?(_ passphrase: String) {
        guard !passphrase.isEmpty else { return nil }
        var pool = 0.0
        if passphrase.contains(where: \.isLowercase) { pool += 26 }
        if passphrase.contains(where: \.isUppercase) { pool += 26 }
        if passphrase.contains(where: \.isNumber) { pool += 10 }
        if passphrase.contains(where: { !$0.isLetter && !$0.isNumber }) { pool += 20 }
        // Repeats add little: "aaaaaaaa" is no harder to guess than "aa".
        let distinct = Double(Set(passphrase).count)
        let length = min(Double(passphrase.count), distinct * 2)
        let bits = length * log2(max(pool, 2))
        self =
            switch bits {
            case ..<35: .weak
            case ..<60: .fair
            case ..<85: .good
            default: .strong
            }
    }

    var label: String {
        switch self {
        case .weak: "Weak. Easy to guess if the server's data ever leaked."
        case .fair: "Fair. A few more words would help."
        case .good: "Good."
        case .strong: "Strong."
        }
    }

    var color: Color {
        switch self {
        case .weak: .red
        case .fair: .orange
        case .good: .yellow
        case .strong: .green
        }
    }
}

/// Four bars that fill as a passphrase gets stronger, with a line saying so.
struct PassphraseStrengthMeter: View {
    let passphrase: String

    var body: some View {
        let strength = PassphraseStrength(passphrase)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(PassphraseStrength.allCases, id: \.self) { step in
                    Capsule()
                        .fill(
                            step.rawValue <= (strength?.rawValue ?? 0)
                                ? AnyShapeStyle(strength?.color ?? .clear) : AnyShapeStyle(.quaternary)
                        )
                        .frame(height: 4)
                }
            }
            Text(strength?.label ?? "Use a few words you'll remember. Longer is safer.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Passphrase strength")
        .accessibilityValue(strength?.label ?? "Not entered yet")
    }
}
