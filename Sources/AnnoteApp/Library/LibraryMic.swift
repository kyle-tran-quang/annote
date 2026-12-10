import Foundation
import Observation
import AnnoteCore

/// Dictation for the Library's note editor (owner, 2026-12-09), and for the island panel's two note fields (`PanelMic`). It is the same
/// recognizer as the island's note card (`Dictation`): on the device only, and nothing is asked until the first press. This class only
/// carries the words to a text field.
///
/// The rules are the card's (`MicBridge`):
/// - Spoken words are appended to what is already typed, with one space between. They never overwrite it.
/// - Stopping keeps what was heard. A session that ends by itself (silence, an error, a device change) keeps it too.
/// - The microphone stops when the editor closes, the item changes, or the window closes.
/// Not run with a real microphone: no permission can be granted from this shell. The checks use a fake recognizer.
@MainActor @Observable
final class LibraryMic {
    let dictation: Dictating
    @ObservationIgnored private var prefix = ""
    @ObservationIgnored private var sink: ((String) -> Void)?
    @ObservationIgnored private var generation = 0

    init(dictation: Dictating? = nil) { self.dictation = dictation ?? Dictation() }

    /// What the button shows.
    var state: MicState {
        switch dictation.state {
        case .listening: .listening
        case .denied, .unavailable: .denied
        case .idle: .idle
        }
    }

    /// The button. Starts, or stops and keeps what was heard. `current` is the text in the field now. `apply` receives the whole new text.
    func toggle(current: String, apply: @escaping (String) -> Void) {
        if dictation.state == .listening { stop(); return }
        generation += 1
        prefix = current.trimmingCharacters(in: .whitespacesAndNewlines)
        sink = apply
        dictation.start()
        follow(generation)
    }

    /// Stops and keeps the words. Safe to call at any time, and more than once.
    func stop() {
        guard sink != nil else { return }
        generation += 1                                // an observation still in flight from this session is ignored
        apply(dictation.stop())
        sink = nil
    }

    /// Stops and drops the session without writing anything more. For when the field is already gone (the panel closed, the edit ended):
    /// `stop()` would put the last words back into a field that was just saved or cleared. Safe at any time, and more than once.
    func cancel() {
        generation += 1
        sink = nil
        _ = dictation.stop()
    }

    /// Words go after what was already typed. Not private: the checks call it with a fake transcript.
    func apply(_ heard: String) {
        let h = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty, let sink else { return }
        sink(prefix.isEmpty ? h : prefix + " " + h)
    }

    /// Follows the transcript while listening.
    private func follow(_ gen: Int) {
        withObservationTracking {
            _ = dictation.text; _ = dictation.state
        } onChange: { [weak self] in
            Task { @MainActor in self?.changed(gen) }
        }
    }
    private func changed(_ gen: Int) {
        guard gen == generation, sink != nil else { return }
        if dictation.state == .listening { apply(dictation.text); follow(gen); return }
        // It ended by itself, or was refused. Keep what was heard, then let go of the field.
        apply(dictation.text)
        sink = nil
    }
}
