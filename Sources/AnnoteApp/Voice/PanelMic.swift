import Foundation
import Observation
import AnnoteCore

/// Dictation for the island panel's two note fields (owner, 2026-12-10): the one at the top, which makes a Note, and the inline one on a
/// Timeline row that has no note yet. It is the same on-device recognizer and the same rules as the note card's microphone (`MicBridge`)
/// and the Library's (`LibraryMic`, which does the carrying of words). This class decides WHICH field the words go to and when the
/// microphone must let go.
///
/// - Spoken words go after what is typed, with one space between. They never overwrite it.
/// - One microphone at a time. Only the button of the field that is listening shows "listening".
/// - It stops, keeping the words, when Return saves the field, when the other field takes over, and when the Summary tab hides the row's field.
/// - It stops and writes nothing more when the field is gone: Esc, Close, a click away, the save shortcut, the Library opening. The words
///   are already in the field by then (they are written as they arrive). A late transcript must never write into a field that was just
///   saved or cleared, because `panelDraft` is not reset when the panel opens again and the words would come back as a second note.
///
/// Not run with a real microphone: no permission can be granted from this shell. The checks use a fake recognizer.
@MainActor @Observable
final class PanelMic {
    enum Target: Equatable { case top, edit(Int) }

    private let model: AppModel
    let mic: LibraryMic
    /// The field that was asked last. Only meaningful while the recognizer is listening.
    private(set) var active: Target?
    @ObservationIgnored private var editingWhenStarted: Int?
    @ObservationIgnored private var watching = false

    init(model: AppModel, dictation: Dictating? = nil) { self.model = model; mic = LibraryMic(dictation: dictation) }

    /// What a field's button shows. A refused microphone shows on both: it is off for the whole app.
    func state(for t: Target) -> MicState {
        switch mic.state {
        case .listening: active == t ? .listening : .idle
        case .denied: .denied
        case .idle: .idle
        }
    }

    /// The button. Starts listening for `t`, or stops and keeps what was heard. Pressing the other field's button moves it there.
    func toggle(_ t: Target) {
        guard model.view == .panel, showing(t) else { return }
        if mic.state == .listening, active != t { mic.stop() }
        active = t
        editingWhenStarted = model.editingID
        mic.toggle(current: text(of: t)) { [weak self] in self?.write($0, to: t) }
        watch()
    }

    /// Return in the top field. The last words heard are in the field before it is saved.
    func submitTop() { if active == .top { mic.stop() }; model.submitPanelNote() }
    /// Return in a row's field.
    func submitEdit() { if case .edit? = active { mic.stop() }; model.submitEdit() }

    // MARK: fields

    private func showing(_ t: Target) -> Bool {
        switch t {
        case .top: true
        case .edit(let id): model.editingID == id && model.tab == .timeline
        }
    }
    private func text(of t: Target) -> String {
        switch t { case .top: model.panelDraft; case .edit: model.editDraft }
    }
    /// A write is dropped unless the field is still there. The model changes first and this class hears a turn later, so a transcript can
    /// arrive after the panel was left (the save shortcut flushes the field and changes the view in one step).
    private func write(_ s: String, to t: Target) {
        guard model.view == .panel else { return }
        switch t {
        case .top: model.panelDraft = s
        case .edit(let id): if model.editingID == id { model.editDraft = s }
        }
    }

    // MARK: letting go

    private func watch() {
        guard !watching else { return }
        watching = true
        step()
    }
    private func step() {
        withObservationTracking {
            _ = model.view; _ = model.editingID; _ = model.tab; _ = mic.dictation.state
        } onChange: { [weak self] in
            Task { @MainActor in self?.changed() }
        }
    }
    /// Not private: the checks call it after a change, because their fake recognizer cannot be observed.
    func changed() {
        guard let a = active, mic.state == .listening else { watching = false; return }    // it ended by itself: `LibraryMic` kept the words
        if model.view != .panel { mic.cancel(); watching = false; return }                  // the panel is gone, and so is the field
        switch a {
        case .top:
            // A row opened its own field: this one keeps its words and stops.
            if model.editingID != editingWhenStarted { mic.stop(); watching = false; return }
        case .edit(let id):
            if model.editingID != id { mic.cancel(); watching = false; return }             // saved, cancelled, or another row took over
            if model.tab != .timeline { mic.stop(); watching = false; return }              // the field is hidden. Its words stay in `editDraft`
        }
        step()
    }
}
