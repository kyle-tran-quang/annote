import CoreGraphics

/// How long since the last key went down anywhere in this login session. Needs no permission: it reads a counter, never which key.
/// `AppModel.secondsSinceKey` is set to this. It decides whether a hot corner may take the keyboard (typed in the last 2 s means no).
public enum TypingClock {
    public static func secondsSinceKey() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }
}
