import AppKit

enum About {
    static func options(info: [String: Any]) -> [NSApplication.AboutPanelOptionKey: Any] {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [.credits: credits]
        if let commit = info["SiftCommit"] as? String {
            options[.applicationVersion] = "unreleased"
            options[.version] = "\(info["CFBundleVersion"] as? String ?? "?"), \(commit)"
        }
        return options
    }

    private static var credits: NSAttributedString {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.paragraphSpacing = 4
        let text = NSMutableAttributedString(
            string: "Made by Sean Fisher\nWebsite  ·  GitHub",
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: centered,
            ])
        for (name, address) in [
            ("Sean Fisher", "https://seanfisher.co"),
            ("Website", "https://siftnotes.xyz"),
            ("GitHub", "https://github.com/srtfisher/sift"),
        ] {
            text.addAttribute(
                .link, value: URL(string: address)!, range: (text.string as NSString).range(of: name))
        }
        return text
    }
}
