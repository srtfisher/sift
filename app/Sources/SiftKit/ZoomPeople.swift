import AppKit
import ApplicationServices
import SiftCore

/// Reads who is unmuted from Zoom's window, through macOS's Accessibility permission.
///
/// Zoom doesn't say who is talking, but it describes everyone's video as "Name, Computer audio
/// unmuted, Video on". When one other person is unmuted, what the call plays is theirs.
public enum ZoomPeople {
    public static var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own request, which leads to System Settings.
    public static func askForAccess() {
        // The constant for this key is a global variable, which strict concurrency refuses.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    struct Sighting: Sendable {
        /// Everyone in view, the owner included.
        let names: [String]
        /// Everyone but the owner who is unmuted. Missing if Zoom isn't showing everyone.
        let unmuted: [String]?
    }

    @concurrent
    static func look(owner: String) async -> Sighting? {
        guard isAllowed,
            let zoom = NSRunningApplication.runningApplications(withBundleIdentifier: "us.zoom.xos").first
        else { return nil }
        let app = AXUIElementCreateApplication(zoom.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        let windows = app.elements(kAXWindowsAttribute)
        guard let meeting = windows.first(where: { $0.string("AXIdentifier") == "zm.meeting.window.main" })
        else { return nil }
        let descriptions = descriptions(in: meeting, depth: 0)
        return Sighting(
            names: names(in: descriptions), unmuted: unmuted(in: descriptions, owner: owner))
    }

    static func names(in descriptions: [String]) -> [String] {
        descriptions.compactMap { Person($0)?.name }
    }

    static func unmuted(in descriptions: [String], owner: String) -> [String]? {
        let people = descriptions.compactMap(Person.init)
        let count = descriptions.lazy.compactMap { text in
            text.firstMatch(of: /participants panel.*?(\d+) participants?/).flatMap { Int($0.1) }
        }.first
        let others = people.filter { !isSamePerson(a: $0.name, b: owner) }
        // Someone out of view might be the one talking, and so might the owner under another name.
        guard people.count == count, others.count == people.count - 1 else { return nil }
        return others.filter(\.isUnmuted).map(\.name)
    }

    private struct Person {
        let name: String
        let isUnmuted: Bool

        init?(_ description: String) {
            guard let match = description.wholeMatch(of: /(.+), [^,]*audio (un)?muted\b.*/) else {
                return nil
            }
            name = plainName(name: String(match.1))
            isUnmuted = match.2 != nil
        }
    }

    private static func descriptions(in element: AXUIElement, depth: Int) -> [String] {
        let own = element.string(kAXDescriptionAttribute)
        if let own, Person(own) != nil { return [own] }
        let children = depth < 6 ? element.elements(kAXChildrenAttribute) : []
        return [own].compactMap(\.self) + children.flatMap { descriptions(in: $0, depth: depth + 1) }
    }
}

extension AXUIElement {
    fileprivate func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(self, attribute as CFString, &value)
        return value
    }

    fileprivate func string(_ attribute: String) -> String? { value(attribute) as? String }

    fileprivate func elements(_ attribute: String) -> [AXUIElement] {
        value(attribute) as? [AXUIElement] ?? []
    }
}
