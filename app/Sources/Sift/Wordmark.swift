import SwiftUI

/// The name written with the logo as its S. The other letters are outlines of Bricolage Grotesque
/// ExtraBold, so the font doesn't ship with the app.
struct Wordmark: View {
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(nsImage: SiftMark.image(size: height)).foregroundStyle(.sift)
            Image(nsImage: Self.letters).resizable()
                .frame(width: height * Self.width / SiftMark.grid, height: height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sift")
        .accessibilityAddTraits(.isImage)
    }

    private static let width: CGFloat = 34.7

    private static let letters: NSImage = {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="\(width)" height="18" \
            viewBox="0 0 \(width) 18"><path d="\(outlines)"/></svg>
            """
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage()
        image.isTemplate = true
        return image
    }()

    private static let outlines = """
         M17.19 14.9 V4.55 H20.37 V14.9Z M18.76 3.8 Q17.86 3.8 17.38 3.42 Q16.9 3.04 16.9 2.31 \
        Q16.9 1.57 17.38 1.18 Q17.86 0.8 18.76 0.8 Q19.68 0.8 20.16 1.19 Q20.65 1.59 20.65 \
        2.31 Q20.65 3.02 20.16 3.41 Q19.68 3.8 18.76 3.8Z M22.33 14.9 V8.57 H20.9 V6.29 L24.06 \
        6.51 V6.35 Q22.86 6.21 22.25 5.78 Q21.65 5.35 21.44 4.8 Q21.23 4.25 21.23 3.8 Q21.23 \
        2.92 21.71 2.26 Q22.19 1.61 23.05 1.25 Q23.9 0.9 24.98 0.9 Q25.86 0.9 26.56 1.14 \
        Q27.25 1.37 27.82 1.82 L27.57 4.72 Q27.04 4.35 26.55 4.16 Q26.06 3.98 25.55 3.98 \
        Q24.96 3.98 24.58 4.23 Q24.19 4.49 24.19 5.04 Q24.19 5.33 24.35 5.59 Q24.51 5.84 24.85 \
        5.99 Q25.19 6.14 25.78 6.14 H27.74 V8.57 H25.47 V14.9Z M32.51 15.14 Q30.68 15.14 29.79 \
        14.2 Q28.9 13.27 28.9 11.31 V7.02 H27.76 V5.02 H27.82 Q29.04 4.86 29.55 4.2 Q30.06 \
        3.55 30.17 2.21 V2.17 H32.04 V4.55 H34.41 V7.1 H32.04 V11.02 Q32.04 11.76 32.4 12.08 \
        Q32.76 12.39 33.29 12.39 Q33.57 12.39 33.86 12.31 Q34.15 12.23 34.41 12.1 V14.86 Q33.8 \
        15.04 33.33 15.09 Q32.86 15.14 32.51 15.14Z
        """
}
