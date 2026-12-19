import SwiftUI
import AppKit
import AnnoteCore

/// What the views can ask the controller for. The controller owns the panel, so only it knows how to take or give the keyboard.
@MainActor @Observable
final class IslandEnvironment {
    var style = IslandStyle.fallback
    var micState: MicState = .idle
    var onMic: () -> Void = {}
    /// A click on the collapsed island or the hover state. Opens the panel and lets it take the keyboard.
    var openFromClick: () -> Void = {}
    /// The fix button of an error ("Open System Settings", "Open Settings").
    var fix: (IslandError) -> Void = { _ in }
    /// "Open Annote" in the panel's header. The notch can hide the menu bar icon, so the panel has its own way to the Library.
    var openLibrary: () -> Void = {}
    /// A click on a row in the panel. Opens that item in the Library window.
    var openItem: (Int) -> Void = { _ in }
    /// Dictation for the panel's two note fields. nil draws no microphone (a render, or a build with no voice wired).
    var panelMic: PanelMic?
    var reduceMotion = false
}

// MARK: root

/// Draws the black island and the current state. The panel is sized by the controller from `IslandLayout`, so this view only has to
/// pin its content to the top centre. Always dark.
struct IslandRootView: View {
    let model: AppModel
    let env: IslandEnvironment

    var body: some View {
        let style = env.style
        let input = IslandLayout.input(model)
        let size = IslandLayout.size(input, style)
        let outline = shape(input.view, size: size, style: style)
        // One box that animates its size from the top edge. The black fill, the hairline and a clip all follow that box. The content
        // inside is laid out at its final size at once and does not animate, so the box's edge reveals it top to bottom on the way
        // open, and covers it bottom to top on the way closed. Nothing is ever drawn below the edge.
        ZStack(alignment: .top) {
            content(input, style: style)
                .frame(width: size.width, height: size.height, alignment: .top)
                .animation(nil, value: size)
                .id(key(input.view))
                .transition(.asymmetric(insertion: .opacity.animation(IslandMotion.fadeIn),
                                        removal: .opacity.animation(IslandMotion.fadeOut)))
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(outline.fill(Color.black))
        .overlay(outline.strokeBorder(style.isNotch ? Color.clear : Ink.hairline, lineWidth: 1))
        .clipShape(outline)
        // The spring ends HERE, on the box only. The fill frame below must not animate: it follows the window, and an animating fill
        // frame is centred in the window while it grows, so the top edge would rise as the bottom edge falls (measured on the real panel).
        .animation(env.reduceMotion ? nil : IslandMotion.spring, value: key(input.view))
        // Autohide: a fade, not a resize. A zero height shape with a hairline can leave a line on screen.
        .opacity(input.hidden ? 0 : 1)
        .animation(env.reduceMotion ? nil : (input.hidden ? IslandMotion.fadeOut : IslandMotion.fadeIn), value: input.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.islandStyle, style)
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
    }

    private func key(_ v: IslandView) -> String {
        switch v {
        case .collapsed: "collapsed"; case .peek: "peek"; case .selecting: "selecting"; case .card: "card"; case .panel: "panel"
        case .error(let e): "error \(e.text)"
        case .confirm(let s): "confirm \(s)"
        case .undo(let s): "undo \(s)"
        case .nudge: "nudge"
        }
    }

    private func shape(_ v: IslandView, size: CGSize, style: IslandStyle) -> IslandShape {
        let open = v != .collapsed
        if style.isNotch { return IslandShape(top: 0, bottom: open ? 26 : 11) }
        if !open { return IslandShape(top: size.height / 2, bottom: size.height / 2) }
        switch v {
        case .selecting, .confirm, .undo: return IslandShape(top: 20, bottom: 20)
        default: return IslandShape(top: 24, bottom: 24)
        }
    }

    @ViewBuilder private func content(_ i: LayoutInput, style: IslandStyle) -> some View {
        switch i.view {
        case .collapsed:
            // With notch gestures off the collapsed island is not a button: no click, no hint, no button role for VoiceOver.
            let gestures = model.notchGestures
            if i.hidden {
                Color.clear      // nothing to click, read or hit while it is hidden
            } else {
                CollapsedView(title: i.title, style: style).contentShape(Rectangle()).onTapGesture { if gestures { env.openFromClick() } }
                    .accessibilityElement(children: .ignore).accessibilityLabel(i.title)
                    .accessibilityHint(gestures ? Words.clickToOpen : "").accessibilityAddTraits(gestures ? .isButton : [])
            }
        case .peek:
            PeekView(model: model, style: style, onNote: { env.openFromClick() }).contentShape(Rectangle()).onTapGesture { env.openFromClick() }
                .accessibilityAddTraits(.isButton)
        case .selecting: SelectingView(style: style)
        case .confirm(let s): ConfirmView(text: s, style: style)
        case .undo(let s): UndoView(text: s, style: style, onUndo: { model.undoFromIsland() })
        case .card: NoteCardView(model: model, style: style, micState: env.micState, onMic: env.onMic)
        case .panel: PanelView(model: model, style: style, mic: env.panelMic, openLibrary: env.openLibrary, openItem: env.openItem)
        case .error(let e): ErrorView(error: e, style: style, onFix: { env.fix(e); model.dismissError() }, onDismiss: { model.dismissError() })
        case .nudge(let m): NudgeView(minutes: m, keys: model.hotkey.caps, style: style, onDismiss: { model.dismissNudge() })
        }
    }
}

// MARK: simple states

/// Collapsed. Island: the project name, four words at most. Notch: nothing, so the black shape merges with the hardware notch.
struct CollapsedView: View {
    let title: String
    let style: IslandStyle
    var body: some View {
        if style.isNotch {
            Color.clear
        } else {
            Text(IslandLayout.collapsedName(title))
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.primary)
                .lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Hover: the project, how to open, the hotkey with a Screenshot button, and an Add note button.
/// Screenshot does what the hotkey does (`hotkeyPressed`). Add note opens the panel, whose note field takes the keyboard.
struct PeekView: View {
    let model: AppModel
    let style: IslandStyle
    let onNote: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.activeName).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary).lineLimit(1)
                Spacer(minLength: 12)
                Text(Words.clickToOpen).font(.system(size: 12)).foregroundStyle(Ink.muted)
            }
            .frame(height: 20)
            HStack(spacing: 4) {
                ForEach(Array(model.hotkey.caps.enumerated()), id: \.offset) { KeyCap(text: $0.element) }
                // What the hotkey saves right now is no longer drawn. VoiceOver still hears it.
                Button(Words.screenshot) { model.hotkeyPressed() }.buttonStyle(IslandButtonStyle())
                    .padding(.leading, 4).accessibilityHint(model.doesNow)
                Spacer(minLength: 8)
                Button(Words.addNote, action: onNote).buttonStyle(IslandButtonStyle())
            }
            .frame(height: IslandLayout.actionHeight)
        }
        .padding(.horizontal, IslandLayout.side)
        .padding(.top, IslandLayout.topPad(style))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// "Drag an area or click a window." and the confirmations. One line, centred below the notch band.
struct ToastView: View {
    let text: String
    let style: IslandStyle
    var body: some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.primary).lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, style.topInset)
    }
}

/// "Drag an area or click a window." while the screenshot area is being chosen.
struct SelectingView: View {
    let style: IslandStyle
    var body: some View { ToastView(text: Words.dragOrClick, style: style) }
}

/// "Saved and copied", "Copied", "Deleted". Four words at most. It takes no keys.
struct ConfirmView: View {
    let text: String
    let style: IslandStyle
    var body: some View { ToastView(text: text, style: style) }
}

/// "Note deleted" and its Undo button, in one row (owner, 2026-12-18). It is the one confirmation with a button, so it does not use
/// `ToastView`. The island is non-activating: a click on Undo works without taking the keyboard, and no key is read here.
struct UndoView: View {
    let text: String
    let style: IslandStyle
    let onUndo: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.primary).lineLimit(1)
            Button(Words.undo, action: onUndo).buttonStyle(IslandButtonStyle())
        }
        .padding(.horizontal, IslandLayout.side)
        .padding(.top, style.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The problem, the fix, and Dismiss. No apology.
struct ErrorView: View {
    let error: IslandError
    let style: IslandStyle
    let onFix: () -> Void
    let onDismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: IslandLayout.gap) {
            Text(error.text).font(.system(size: 13)).foregroundStyle(Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if let fix = error.fix { Button(fix, action: onFix).buttonStyle(IslandButtonStyle(prominent: true)) }
                Button(Words.dismiss, action: onDismiss).buttonStyle(IslandButtonStyle())
                Spacer(minLength: 0)
            }
            .frame(height: 28)
        }
        .padding(.horizontal, IslandLayout.side)
        .padding(.top, IslandLayout.topPad(style))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The nudge: how much work since the last save, the shortcut that saves, and Dismiss. No Snooze. No sound, no focus (the island is
/// non-activating). The shortcut is shown so the cue comes with its action. It closes by itself after 7 seconds.
struct NudgeView: View {
    let minutes: Int
    let keys: [String]
    let style: IslandStyle
    let onDismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: IslandLayout.gap) {
            Text(Words.nudgeLine(minutes)).font(.system(size: 13)).foregroundStyle(Ink.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(Array(keys.enumerated()), id: \.offset) { KeyCap(text: $0.element) }
                Text(Words.nudgeDo).font(.system(size: 12)).foregroundStyle(Ink.muted).padding(.leading, 4).lineLimit(1)
                Spacer(minLength: 8)
                Button(Words.dismiss, action: onDismiss).buttonStyle(IslandButtonStyle())
            }
            .frame(height: 28)
        }
        .padding(.horizontal, IslandLayout.side)
        .padding(.top, IslandLayout.topPad(style))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

// MARK: shared pieces

/// A saved picture, cut down to what a card needs. Loaded once per file. Screenshots are small, so the first load is synchronous.
enum Thumbnail {
    private static let cache = NSCache<NSString, NSImage>()
    static func image(at url: URL, maxPixel: Int = 900) -> NSImage? {
        let key = "\(url.path)@\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        cache.setObject(img, forKey: key)
        return img
    }
}

/// The one-line note field. Used by the note card, the panel and the inline edit. Return submits. Esc and Command-Return are NOT
/// handled here: the controller's local key monitor owns them and exists only while the panel is key.
/// While rendering (ImageRenderer cannot draw AppKit text fields) it draws a stand-in with the same metrics.
struct NoteField: View {
    @Binding var text: String
    let placeholder: String
    let wantsFocus: Bool
    var size: CGFloat = 15
    let onSubmit: () -> Void
    var onEdit: () -> Void = {}

    @FocusState private var focused: Bool
    @Environment(\.isRendering) private var rendering
    private let caret = Color(red: 0.30, green: 0.52, blue: 1.0)

    var body: some View {
        if rendering {
            HStack(spacing: 1) {
                // The caret shows only when the field would have the keyboard.
                if text.isEmpty { if wantsFocus { Rectangle().fill(caret).frame(width: 2, height: size + 3) }; Text(placeholder).foregroundStyle(Ink.muted) }
                else { Text(text).foregroundStyle(Ink.primary).lineLimit(1); if wantsFocus { Rectangle().fill(caret).frame(width: 2, height: size + 3) } }
                Spacer(minLength: 0)
            }
            .font(.system(size: size))
        } else {
            // The system draws a prompt in its own dim colour and ignores ours (seen in a snapshot of the real view: too faint on black).
            // So the field has no prompt and the placeholder is drawn on top, never hit-tested.
            TextField("", text: $text)
                .textFieldStyle(.plain).focusEffectDisabled()
                .overlay(alignment: .leading) {
                    if text.isEmpty { Text(placeholder).font(.system(size: size)).foregroundStyle(Ink.muted).allowsHitTesting(false).padding(.leading, 1) }
                }
                .font(.system(size: size)).foregroundStyle(Ink.primary).tint(caret)
                .focused($focused)
                .onSubmit(onSubmit)
                .onChange(of: text) { onEdit() }
                .onAppear { if wantsFocus { focused = true } }
                .onChange(of: wantsFocus) { _, now in if now { focused = true } }
                // The window becomes key a moment after the view appears. Ask again then.
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                    if wantsFocus { DispatchQueue.main.async { focused = true } }
                }
        }
    }
}

/// Project name with a chevron. A native menu, so the system draws it.
struct ProjectMenu: View {
    let name: String
    let projects: [Project]
    let size: CGFloat
    let weight: Font.Weight
    let choose: (String) -> Void
    var maxWidth: CGFloat = 200
    /// The last entry, "New project" with a plus (owner, 2026-12-17). nil leaves it out.
    var addProject: (() -> Void)? = nil
    @Environment(\.isRendering) private var rendering

    var body: some View {
        if rendering { label } else {
            Menu {
                ForEach(projects) { p in Button(p.name) { choose(p.id) } }
                if let addProject {
                    Divider()
                    Button(action: addProject) { Label(Words.newProject, systemImage: "plus") }
                }
            } label: { label }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true).frame(maxWidth: maxWidth + 14, alignment: .leading)
            .padding(.leading, -4)        // the borderless menu button adds about 4 pt of inset (seen in a snapshot of the real view)
        }
    }
    /// The name, cut by measuring, so the chevron after it is never the part that gets cut. The chevron and the gap before it take
    /// `chevronRoom`, so a name cut right at the limit still leaves them space (seen in a render: without it SwiftUI added its own
    /// ellipsis and dropped the chevron).
    private static let chevronRoom: CGFloat = 20
    private var fitted: String {
        let w: (String) -> CGFloat = { IslandLayout.textWidth($0, size, weight == .semibold ? .semibold : .regular) }
        let room = maxWidth - Self.chevronRoom + 14
        guard w(name) > room else { return name }
        var t = name
        while !t.isEmpty, w(t + "...") > room { t.removeLast() }
        return t.trimmingCharacters(in: .whitespaces) + "..."
    }

    /// ONE Text with an inline chevron. A Menu label made of a Text and an Image is split by AppKit and the image jumps in front of the
    /// name (seen in a snapshot of the real view), so the chevron is part of the text run.
    private var label: some View {
        (Text(fitted).font(.system(size: size, weight: weight)).foregroundColor(Ink.primary)
         + Text("  ")
         + Text(Image(systemName: "chevron.down")).font(.system(size: 9, weight: .bold)).foregroundColor(Ink.secondary))
            .lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: maxWidth + 14, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// The name field that takes the project menu's place after "New project" (owner, 2026-12-17). Return makes the project. Esc is the
/// controller's (`KeyRouter.cancelNaming`). Clicking away from an empty field closes it, as in the Library's sidebar. It always asks for the
/// keyboard: choosing the entry is the click that lets the island take it. While rendering it draws a stand-in with the same metrics.
struct ProjectNameField: View {
    @Binding var text: String
    let size: CGFloat
    var maxWidth: CGFloat = 200
    let onSubmit: () -> Void
    let onCancel: () -> Void
    @FocusState private var focused: Bool
    /// Set once the field has held the keyboard. Losing focus closes an empty field only after that, so a field that opens before its window
    /// is key (a corner card) is not closed by the focus it never had yet.
    @State private var hadFocus = false
    @Environment(\.isRendering) private var rendering
    private let caret = Color(red: 0.30, green: 0.52, blue: 1.0)

    var body: some View {
        Group {
            if rendering {
                HStack(spacing: 1) {
                    if text.isEmpty { Rectangle().fill(caret).frame(width: 2, height: size + 3); Text(Words.newProject).foregroundStyle(Ink.muted) }
                    else { Text(text).foregroundStyle(Ink.primary).lineLimit(1); Rectangle().fill(caret).frame(width: 2, height: size + 3) }
                    Spacer(minLength: 0)
                }
                .font(.system(size: size, weight: .semibold))
            } else {
                // As in NoteField: the system's own prompt colour is too faint on black, so the placeholder is drawn on top.
                TextField("", text: $text)
                    .textFieldStyle(.plain).focusEffectDisabled()
                    .overlay(alignment: .leading) {
                        if text.isEmpty { Text(Words.newProject).font(.system(size: size, weight: .semibold)).foregroundStyle(Ink.muted).allowsHitTesting(false) }
                    }
                    .font(.system(size: size, weight: .semibold)).foregroundStyle(Ink.primary).tint(caret)
                    .focused($focused)
                    .onSubmit(onSubmit)
                    .onAppear { focused = true }
                    // The window becomes key a moment after the view appears (a card that had no keyboard). Ask again then.
                    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                        DispatchQueue.main.async { focused = true }
                    }
                    .onChange(of: focused) { _, now in
                        if now { hadFocus = true }
                        else if hadFocus && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { onCancel() }
                    }
            }
        }
        .padding(.horizontal, 8).frame(width: maxWidth + 14, height: 24, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Ink.well))
    }
}

/// A vertical scroll area. ImageRenderer draws nothing inside a ScrollView, so while rendering it is a clipped stack with the same layout.
struct IslandScroll<Content: View>: View {
    @Environment(\.isRendering) private var rendering
    @ViewBuilder let content: Content
    var body: some View {
        if rendering {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .top) { VStack(spacing: 0) { content } }.clipped()
        } else {
            ScrollView(.vertical, showsIndicators: false) { content }.scrollIndicators(.never)
        }
    }
}
