import AppKit
import AnnoteCore
import SwiftUI

/// The note's text box on the item page (owner, 2026-12-12: "a proper text box when clicked, that you can enter to go down"). A real
/// multi-line `NSTextView`, not a one-line `TextField`: Return adds a line, Command Return saves, Esc drops what was typed, and losing
/// the keyboard saves (the owner's click-away rule). The save button and the microphone are the page's own (`LibraryNoteTitle`).
///
/// TextKit 1 on purpose (`usingTextLayoutManager: false`): the height is measured from the layout manager, and asking a TextKit 2 view
/// for `layoutManager` quietly switches it over anyway.
/// UNVERIFIED in a real window: the caret, selection and spelling feel, and that Esc reaches `cancelOperation:` with the system's key
/// bindings. The checks send real key events to the view, but offscreen.
struct LibraryNoteEditor: NSViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat
    var onSave: () -> Void
    var onCancel: () -> Void
    var onEndEditing: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NoteTextView {
        let v = NoteTextView(usingTextLayoutManager: false)
        v.delegate = context.coordinator
        v.drawsBackground = false
        v.isRichText = false; v.importsGraphics = false; v.allowsUndo = true
        v.isVerticallyResizable = false; v.isHorizontallyResizable = false
        v.textContainerInset = .zero
        v.textContainer?.lineFragmentPadding = 0
        v.textContainer?.widthTracksTextView = true
        // A note is the person's own words: no curly quotes, no long dashes made from two hyphens.
        v.isAutomaticQuoteSubstitutionEnabled = false
        v.isAutomaticDashSubstitutionEnabled = false
        v.isAutomaticTextReplacementEnabled = false
        v.setAccessibilityLabel(Words.placeholder)
        v.string = text
        v.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        return v
    }

    func updateNSView(_ v: NoteTextView, context: Context) {
        context.coordinator.parent = self
        v.onSave = onSave; v.onCancel = onCancel
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        if v.font != font { v.font = font; v.textColor = .labelColor; v.insertionPointColor = .controlAccentColor }
        // Dictation writes into the draft from outside. Typing writes it from inside, so the two are already equal then.
        if v.string != text, !v.hasMarkedText() {
            v.string = text
            v.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NoteTextView, context: Context) -> CGSize? {
        let w = proposal.width.map { $0.isFinite ? $0 : 300 } ?? 300
        return CGSize(width: w, height: nsView.height(for: w))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LibraryNoteEditor
        init(_ p: LibraryNoteEditor) { parent = p }
        func textDidChange(_ n: Notification) {
            guard let v = n.object as? NSTextView else { return }
            parent.text = v.string
        }
        func textDidEndEditing(_ n: Notification) { parent.onEndEditing() }
    }
}

/// The text view behind `LibraryNoteEditor`. Return is left to the system, which adds a line.
final class NoteTextView: NSTextView {
    var onSave: (() -> Void)?
    var onCancel: (() -> Void)?
    private var wantsFocus = true

    /// The height the text needs at `width`, at least one line, so the box does not collapse while it is empty.
    func height(for width: CGFloat) -> CGFloat {
        guard let lm = layoutManager, let tc = textContainer else { return 24 }
        tc.containerSize = NSSize(width: max(width, 1), height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        let line = ceil(lm.defaultLineHeight(for: font ?? .systemFont(ofSize: 14)))
        return max(ceil(lm.usedRect(for: tc).height), line)
    }

    private func isCommandReturn(_ e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        return flags == .command && (e.keyCode == 36 || e.keyCode == 76)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isCommandReturn(event), window?.firstResponder === self { onSave?(); return true }
        return super.performKeyEquivalent(with: event)
    }
    override func keyDown(with event: NSEvent) {
        if isCommandReturn(event) { onSave?(); return }
        super.keyDown(with: event)
    }
    /// Esc, by the system's key bindings. Not while an input method is composing: Esc then belongs to the composition.
    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() { super.cancelOperation(sender); return }
        onCancel?()
    }

    /// The box opens ready to type in (a click on the note is what opened it).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard wantsFocus, let w = window else { return }
        wantsFocus = false
        DispatchQueue.main.async { [weak self, weak w] in
            guard let self, let w, self.window === w else { return }
            w.makeFirstResponder(self)
        }
    }
}
