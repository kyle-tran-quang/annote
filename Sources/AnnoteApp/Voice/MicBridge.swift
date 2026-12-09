import Foundation
import Observation
import AnnoteCore

/// Connects the note card's microphone button to `Dictation` and to `AppModel.draft`.
///
/// The rules (PRD 5.5, designs/02b line 395, and the voice review):
/// - Dictated words are APPENDED to what the user already typed. They never overwrite it.
/// - The microphone stops the moment the card goes away, however it goes: Return, Esc, the hotkey, clicking away, Undo, the panel opening.
/// - An empty card does not hand the keyboard back while the microphone is open. Dictating counts as being at work.
/// - The final words are read when stopped, not by watching the state flip.
/// Dictation itself and the permission prompts have NOT been run (no permission can be granted from this shell).
@MainActor @Observable
public final class MicBridge {
    private let model: AppModel
    public let dictation: Dictating
    @ObservationIgnored private var prefix = ""
    @ObservationIgnored private var watching = false

    public init(model: AppModel, dictation: Dictating? = nil) { self.model = model; self.dictation = dictation ?? Dictation() }

    /// What the button shows.
    public var state: MicState {
        switch dictation.state {
        case .listening: .listening
        case .denied, .unavailable: .denied
        case .idle: .idle
        }
    }

    /// The button. Starts, or stops and keeps what was heard.
    public func toggle() {
        guard model.view == .card else { return }
        if dictation.state == .listening { finish() } else { begin() }
    }

    func begin() {
        prefix = model.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        model.holdIdle = true                    // an empty card must not close while the microphone is open or the prompt is up
        dictation.start()
        if dictation.state == .denied || dictation.state == .unavailable { model.holdIdle = false }
        follow()
    }

    /// Stops and keeps the words. The transcript is read from `stop()`, which returns what was heard so far.
    @discardableResult
    func finish() -> String {
        let heard = dictation.stop()
        apply(heard)
        model.holdIdle = false
        model.draftChanged()
        return heard
    }

    /// Words go after what the user already typed, with one space between.
    public func apply(_ heard: String) {
        let h = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty else { return }
        model.draft = prefix.isEmpty ? h : prefix + " " + h
    }

    /// Follows the transcript while listening, and shuts the microphone when the card is gone.
    private func follow() {
        guard !watching else { return }
        watching = true
        step()
    }
    private func step() {
        withObservationTracking {
            _ = dictation.text; _ = dictation.state; _ = model.view; _ = model.cardItemID
        } onChange: { [weak self] in
            Task { @MainActor in self?.changed() }
        }
    }
    private func changed() {
        if model.view != .card {
            // The card is gone. Close the microphone now and keep nothing it heard after that.
            if dictation.state == .listening || dictation.state == .idle { _ = dictation.stop() }
            model.holdIdle = false; watching = false; return
        }
        if dictation.state == .listening { apply(dictation.text) }
        if dictation.state != .listening {               // it ended by itself (silence, error, device change): keep the words
            if !dictation.text.isEmpty { apply(dictation.text) }
            model.holdIdle = false; model.draftChanged(); watching = false; return
        }
        step()
    }
}
