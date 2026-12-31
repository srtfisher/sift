import SwiftUI

/// Bricolage Grotesque, which Sift is set in. Outside the app bundle, where the font isn't
/// registered, this is the system font.
enum BrandFont {
    enum Weight: Int {
        case regular = 400
        case medium = 500
        case semibold = 600
        case bold = 700

        fileprivate var system: NSFont.Weight {
            switch self {
            case .regular: .regular
            case .medium: .medium
            case .semibold: .semibold
            case .bold: .bold
            }
        }
    }

    private struct Key: Hashable {
        let size: CGFloat
        let weight: Weight
    }

    private static var made: [Key: NSFont] = [:]

    static func font(size: CGFloat, _ weight: Weight = .regular) -> NSFont {
        let key = Key(size: size, weight: weight)
        if let font = made[key] { return font }
        let font = make(size: size, weight: weight)
        made[key] = font
        return font
    }

    private static func make(size: CGFloat, weight: Weight) -> NSFont {
        let weightAxis = 0x7767_6874  // "wght"
        let sizeAxis = 0x6F70_737A  // "opsz"
        // Without a value for each, the file's defaults draw small text as a heavy headline.
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: "Bricolage Grotesque",
            .variation: [weightAxis: CGFloat(weight.rawValue), sizeAxis: min(96, max(12, size))],
        ])
        guard let font = NSFont(descriptor: descriptor, size: size),
            font.familyName == "Bricolage Grotesque"
        else { return .systemFont(ofSize: size, weight: weight.system) }
        return font
    }

    /// A meeting's title. Long ones are smaller, so they don't push the notes off the screen.
    static func title(_ text: String) -> NSAttributedString {
        let size: CGFloat = text.count > 60 ? 28 : text.count > 32 ? 36 : 46
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 0.9
        return NSAttributedString(
            string: text,
            attributes: [
                .font: font(size: size, .bold), .kern: size * -0.03, .paragraphStyle: paragraph,
                .foregroundColor: NSColor.siftTitle,
            ])
    }
}

extension Font {
    static func brand(size: CGFloat, _ weight: BrandFont.Weight = .regular) -> Font {
        Font(BrandFont.font(size: size, weight))
    }

    static func brand(_ style: NSFont.TextStyle, _ weight: BrandFont.Weight? = nil) -> Font {
        let size = NSFont.preferredFont(forTextStyle: style).pointSize
        return brand(size: size, weight ?? (style == .headline ? .semibold : .regular))
    }
}

extension View {
    /// The font and color a window starts with. Views in AppKit hosts don't inherit them.
    func branded() -> some View { font(.brand(.body)).tint(.sift) }
}
