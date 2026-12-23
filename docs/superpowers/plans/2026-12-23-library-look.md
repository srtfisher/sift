# Library Look Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give Sift's library window the Stream look, an Appearance setting, and a short confetti moment when notes arrive.

**Architecture:** Core reports whether a meeting has open action items. SwiftUI draws the sidebar's dots, and the notes editor draws its own task circles and hosts the arrival dots, whose positions are a pure function of time. `LibraryModel` decides when the moment plays.

**Tech Stack:** Rust with UniFFI, SwiftUI and AppKit on macOS 26, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-23-library-look-design.md`

## Global Constraints

- Tomato `#C93321` (`#F0533F` for dots in dark), butter `#FFD35C`, enamel `#CFE4EC`, navy `#14213A`.
- Bricolage Grotesque is for meeting titles only. If the font is missing, use the system font.
- Reduce Motion skips the dots.
- If the ribbon doesn't look right, remove it and keep the dots.
- Never install over the owner's app or use its settings. Check the look in a separate development bundle with made-up meetings.

## Review Focus

- Long titles or a narrow window leave no empty space: the dots must not cross text (Task 5).
- Notes finish while the window is hidden: the moment waits (Task 4).
- Someone renames or removes "Your action items": no dot, no error (Task 1).
- Tasks in a code block or another section don't count as yours (Task 1).
- An unknown stored appearance falls back to System (Task 2).

### Task 1: Open action items

**Files:** `core/src/archive.rs`
**Produces:** `ArchivedMeeting.has_open_items: bool` (`hasOpenItems` in Swift)

- [ ] Test `open_items_are_only_the_owners`: true for an unchecked task under `## Your action items`; false when it is checked, sits under `## Everyone else`, or the heading is missing.
- [ ] Implement `fn has_open_items(body: &str) -> bool`, then run `cargo test -p sift-core archive`.

### Task 2: Appearance

**Files:** `Support.swift`, `AppModel.swift`, `SettingsView.swift`, `SettingsTests.swift`
**Produces:** `enum Appearance: String, CaseIterable { case system, light, dark }` with `label`, `nsAppearance: NSAppearance?` and `init(stored: String?)`; `AppModel.appearance`

- [ ] Test: `Appearance(stored: nil)` and `(stored: "sepia")` are `.system`; `.system.nsAppearance` is nil; light and dark map to `.aqua` and `.darkAqua`.
- [ ] Implement. Store under `appearance` in `UserDefaults`, set `NSApp.appearance` at launch and on change. Picker is first in General.

### Task 3: Sidebar, title, tags and tasks

**Files:** create `Stream.swift` and `BrandFont.swift`; modify `LibraryView.swift`, `TagBar.swift`, `MarkdownEditor.swift`, `Info.plist`, `build-app.sh`; add the font and its license under `app/Resources/Fonts/`
**Produces:** `StreamDot(kind:)` with kinds `.selected`, `.open`, `.plain`, `.writing`; `BrandFont.title(size: CGFloat) -> NSFont`

- [ ] Build the ribbon first and look at it in light and dark, scrolled and unscrolled. Keep or remove it.
- [ ] Gray selection, butter tags, butter and tomato task circles, title font. VoiceOver says "Has open action items".

### Task 4: When the moment plays

**Files:** `LibraryModel.swift`, `AppModel.swift`, `LibraryModelTests.swift`
**Produces:** `LibraryModel.isInView: Bool`, `awaitsArrival: Bool`, `arriving: String?`, `beginArrival(animated: Bool)`

- [ ] Tests: finished notes play once when opened; nothing plays while `isInView` is false or another page shows; a meeting that wasn't just written never plays; `animated: false` uses it up without setting `arriving`.
- [ ] Implement, with `isInView` following the library window's occlusion state.

### Task 5: The dots

**Files:** create `Arrival.swift` and `ArrivalTests.swift`; modify `MarkdownEditor.swift`, `Stream.swift`, `Panel.swift`
**Produces:** `ArrivalPath(freeArea: CGRect, lineY: CGFloat, start: CGFloat)` with `func position(of dot: Int, at time: TimeInterval) -> (point: CGPoint, radius: CGFloat, opacity: Double)`

- [ ] Tests: while above the line, dots stay inside `freeArea`; with less than 140 points free they only travel along the line; all are past the left edge when it ends.
- [ ] Implement in the editor, the sidebar dot's landing, and the panel's four dots.

### Task 6: Finish

- [ ] Retake `docs/images` library pictures and the site's, update `docs/using-sift.md`, run the full suites, open the pull request.
