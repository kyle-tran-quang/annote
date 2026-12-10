import AppKit
import Observation
import AnnoteCore
@testable import AnnoteApp

/// Like `FakeDictation`, but observable, as the real `Dictation` is. `LibraryMic` follows the transcript through observation, so a plain
/// class would never tell it anything. Only the recognizer and the microphone are faked.
@MainActor @Observable final class ObservableFakeDictation: Dictating {
    var state: Dictation.State = .idle
    var text = ""
    @ObservationIgnored var starts = 0
    @ObservationIgnored var stops = 0
    /// The microphone is refused: `start()` ends in `.denied`, as the real recognizer does when permission is off.
    @ObservationIgnored var refuse = false
    func start() { starts += 1; text = ""; state = refuse ? .denied : .listening }
    @discardableResult func stop() -> String { stops += 1; if state == .listening { state = .idle }; return text }
}

// ---------- the Library note editor's microphone (owner, 2026-12-09), against the same fake ----------
@MainActor func libraryMicChecks(_ report: @escaping (String, Bool, String) -> Void) async {
    func check(_ name: String, _ ok: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") { report(name, ok(), detail()) }
    func settle() async { for _ in 0..<20 { await Task.yield() } }
    do {
        let d = FakeDictation(), m = LibraryMic(dictation: d); var field = "Already typed"
        m.toggle(current: field) { field = $0 }
        check("library mic: the button starts listening", d.starts == 1 && m.state == .listening)
        d.text = "and spoken"; m.apply(d.text)
        check("library mic: speech goes after what was typed, never over it", field == "Already typed and spoken", field)
        d.text = "and spoken more"; m.apply(d.text)
        check("library mic: a later partial result replaces the spoken part only", field == "Already typed and spoken more", field)
        m.toggle(current: field) { field = $0 }
        check("library mic: the button again stops it and keeps the words", d.stops == 1 && m.state == .idle && field == "Already typed and spoken more", field)
    }
    do {
        let d = FakeDictation(), m = LibraryMic(dictation: d); var field = ""
        m.toggle(current: field) { field = $0 }
        d.text = "first words"; m.apply(d.text)
        check("library mic: an empty field takes the words with no leading space", field == "first words", "'\(field)'")
    }
    do {
        // The transcript arrives through observation, which is how the real recognizer reports it. Nothing calls apply by hand here.
        let d = ObservableFakeDictation(), m = LibraryMic(dictation: d); var field = "Typed"
        m.toggle(current: field) { field = $0 }
        d.text = "heard live"
        await settle()
        check("library mic: the live transcript reaches the field by itself", field == "Typed heard live", field)
        d.state = .idle                                    // it ended by itself: silence, an error, a device change
        await settle()
        check("library mic: a session that ends by itself keeps the words", field == "Typed heard live", field)
        d.text = "late words"; await settle()
        check("library mic: and a transcript after that does not touch the field", field == "Typed heard live", field)
    }
    do {
        let d = FakeDictation(), m = LibraryMic(dictation: d); var field = "Typed"
        m.toggle(current: field) { field = $0 }
        d.text = "kept"; m.stop()
        check("library mic: stop() keeps what was heard and closes the microphone", field == "Typed kept" && d.stops == 1 && m.state == .idle, field)
        d.text = "after stop"; await settle()
        check("library mic: nothing heard after stop() is written", field == "Typed kept", field)
        m.stop()
        check("library mic: stop() twice is harmless", field == "Typed kept" && d.stops == 1, "stops \(d.stops)")
    }
    do {
        let d = FakeDictation(), m = LibraryMic(dictation: d); var field = "Typed"
        m.stop()
        check("library mic: stop() with nothing started does nothing", d.stops == 0 && field == "Typed")
        d.denyNext = true; m.toggle(current: field) { field = $0 }
        check("library mic: a denied microphone shows the denied state", m.state == .denied)
        await settle()
        check("library mic: and leaves the field alone", field == "Typed", field)
    }
    do {
        // Closing the Library window stops it. Same fake, through the real state object.
        let rig = Rig(); defer { rig.cleanup() }
        let st = LibraryState(model: rig.model); let d = FakeDictation(); st.mic = LibraryMic(dictation: d)
        var field = ""
        st.mic.toggle(current: field) { field = $0 }
        d.text = "unsaved"; st.mic.apply(d.text)
        st.windowClosed()
        check("library mic: closing the window stops the microphone", d.state == .idle && d.stops >= 1)
        check("library mic: and keeps what was heard in the field", field == "unsaved", field)
    }
}
