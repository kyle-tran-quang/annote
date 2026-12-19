import CoreGraphics

/// How long since the last key went down anywhere in this login session. Needs no permission: it reads a counter, never which key.
/// `AppModel.secondsSinceKey` is set to this. It decides whether a hot corner may take the keyboard (typed in the last 2 s means no).
public enum TypingClock {
    /// How long since any input at all: a key, a click, a scroll or the pointer moving, in any app. Needs no permission and reads no content.
    /// The nudge counts a minute as active when this is under two minutes (Nudge.swift).
    public static func secondsSinceInput() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
    public static func secondsSinceKey() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }
}
