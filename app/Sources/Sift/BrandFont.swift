import AppKit

/// Bricolage Grotesque, for meeting titles. Outside the app bundle, where the font isn't
/// registered, this is the system font.
enum BrandFont {
    static func title(size: CGFloat) -> NSFont {
        let weight = 0x7767_6874  // "wght"
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: "Bricolage Grotesque",
            .variation: [weight: 700],
        ])
        guard let font = NSFont(descriptor: descriptor, size: size),
            font.familyName == "Bricolage Grotesque"
        else { return .systemFont(ofSize: size, weight: .bold) }
        return font
    }
}
