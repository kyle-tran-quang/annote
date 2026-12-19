import Foundation

public enum CloseMode: Sendable { case save, skip, idle }

/// The timing and keyboard rules from AGENTS.md "Interaction model" and "Hot corner", kept here so they are one place and tested.
public enum NoteRules {
    public static let idleSeconds = 8.0          // an empty card hands the keyboard back after this long
    public static let hoverRearmSeconds = 3.0    // after the pointer leaves an empty card
    public static let cornerDwell = 0.4          // the pointer must rest in the corner this long
    public static let cornerCooldown = 1.5
    public static let typingWindow = 2.0         // a corner trigger never takes the keyboard from someone who typed this recently
    public static let toastSeconds = 1.6
    public static let errorSeconds = 7.0
    /// How long a delete can be undone, in the Library's bar and in the island's "Note deleted" state. One number, so the two end together.
    public static let undoSeconds = 6.0
    /// Autohide (owner, 2026-12-12): the pointer rests in the zone at the top middle this long before the hidden island shows,
    /// and stays away from it this long before it hides again. Both are guesses to be felt on a real screen.
    public static let revealDwell = 0.3
    public static let revealHideDelay = 0.6

    /// Return, clicking away and the hotkey keep the text. Esc drops it. An empty note changes nothing.
    /// nil means "leave the note as it is".
    public static func noteToStore(_ mode: CloseMode, draft: String) -> String? {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return mode == .skip || t.isEmpty ? nil : t
    }
    /// A card with text never closes by itself.
    public static func shouldIdleClose(draft: String, pointerInside: Bool) -> Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !pointerInside
    }
    public static func cornerTakesKeyboard(secondsSinceKey: Double) -> Bool { secondsSinceKey >= typingWindow }
}
