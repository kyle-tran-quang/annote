import CAnnoteCore
import Foundation

public enum CloseMode: Sendable { case save, skip, idle }

/// The timing and keyboard rules from AGENTS.md "Interaction model" and "Hot corner", kept in `annote_core::note_rules` so they are one place and tested.
public enum NoteRules {
    public static let idleSeconds = annote_note_rules_constant("idle_seconds")                 // an empty card hands the keyboard back after this long
    public static let hoverRearmSeconds = annote_note_rules_constant("hover_rearm_seconds")    // after the pointer leaves an empty card
    public static let cornerDwell = annote_note_rules_constant("corner_dwell")                 // the pointer must rest in the corner this long
    public static let cornerCooldown = annote_note_rules_constant("corner_cooldown")
    public static let typingWindow = annote_note_rules_constant("typing_window")               // a corner trigger never takes the keyboard from someone who typed this recently
    public static let toastSeconds = annote_note_rules_constant("toast_seconds")
    public static let errorSeconds = annote_note_rules_constant("error_seconds")
    /// How long a delete can be undone, in the Library's bar and in the island's "Note deleted" state. One number, so the two end together.
    public static let undoSeconds = annote_note_rules_constant("undo_seconds")
    /// Autohide (owner, 2026-12-12): the pointer rests in the zone at the top middle this long before the hidden island shows,
    /// and stays away from it this long before it hides again. Both are guesses to be felt on a real screen.
    public static let revealDwell = annote_note_rules_constant("reveal_dwell")
    public static let revealHideDelay = annote_note_rules_constant("reveal_hide_delay")

    /// Return, clicking away and the hotkey keep the text. Esc drops it. An empty note changes nothing.
    /// nil means "leave the note as it is".
    public static func noteToStore(_ mode: CloseMode, draft: String) -> String? {
        let m: Int32
        switch mode {
        case .save: m = 0
        case .skip: m = 1
        case .idle: m = 2
        }
        return RustBridge.takeString(annote_note_rules_note_to_store(m, draft))
    }
    /// A card with text never closes by itself.
    public static func shouldIdleClose(draft: String, pointerInside: Bool) -> Bool {
        annote_note_rules_should_idle_close(draft, pointerInside)
    }
    public static func cornerTakesKeyboard(secondsSinceKey: Double) -> Bool {
        annote_note_rules_corner_takes_keyboard(secondsSinceKey)
    }
}
