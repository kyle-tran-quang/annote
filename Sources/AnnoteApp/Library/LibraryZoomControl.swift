import SwiftUI
import AnnoteCore

/// One zoom control, four stops (PRD 5.8). A small pill at the bottom left of the content: the system's own Slider with four stops
/// (it draws its own tick marks), a zoom out button at its left end (Big picture) and a zoom in button at its right end (Close-up).
/// Click, snap to a stop and drag are the Slider's own. The pill also takes the arrow keys, Home and End when it has focus, as it did
/// with the hand-drawn track. The pinch gesture is on the timeline itself (see LibraryTimeline) and goes to the same `LibraryState.step`.
/// The stop's name is a tooltip and is spoken (`accessibilityValue`). It is not drawn, so the pill stays small.
/// The pill's surface is Liquid Glass on macOS 26 and later and a material before it (see `libraryGlass`).
///
/// UNVERIFIED: the keys. A key event needs a key window, and this shell cannot make one (isKeyWindow stayed false), so arrows, Home
/// and End were not run against the Slider. If the Slider and the pill both react to one arrow press, a person will see a double step.
/// If so, remove the arrow cases below and keep Home and End. Click, snap and drag WERE run, with real mouse events (AnnoteChecks).
struct LibraryZoomControl: View {
    let stop: ZoomStop
    let enabled: Bool
    /// On the Themes canvas the stops are zoom levels, not a grouping by day, week or month, so only the stop's name is spoken.
    var onCanvas = false
    let set: (ZoomStop) -> Void
    @FocusState private var focused: Bool

    /// Slider value 1 to 4, left to right: Big picture is 1 and Close-up is 4, like the minus and plus buttons.
    static func value(of stop: ZoomStop) -> Double { 4 - 3 * stop.fraction }
    static func stop(at value: Double) -> ZoomStop { ZoomStop.nearest(toFraction: (4 - value) / 3) }

    private var slider: Binding<Double> {
        Binding(get: { Self.value(of: stop) }, set: { set(Self.stop(at: $0)) })
    }

    var body: some View {
        Slider(value: slider, in: 1...4, step: 1) {
            Text(Words.Library.zoom)
        } minimumValueLabel: {
            stepButton("minus.magnifyingglass", label: Words.Library.zoomOut, off: stop == .bigPicture) { set(stop.moved(by: 1)) }
        } maximumValueLabel: {
            stepButton("plus.magnifyingglass", label: Words.Library.zoomIn, off: stop == .closeUp) { set(stop.moved(by: -1)) }
        } onEditingChanged: { _ in focused = true }
        .labelsHidden()
        .focusable(false)           // the pill takes the keys below, so a focused Slider cannot step a second time (UNVERIFIED, see above)
        .accessibilityLabel(Words.Library.zoom)
        .accessibilityValue(onCanvas ? stop.name : stop.spoken)
        .frame(width: 150)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .libraryGlass("zoom", radius: 11)
        .opacity(enabled ? 1 : 0.45)
        .disabled(!enabled)
        .allowsHitTesting(enabled)
        .help(stop.name)
        .focusable(enabled)
        .focused($focused)
        .onKeyPress(phases: [.down, .repeat]) { press in
            switch press.key {
            case .rightArrow, .upArrow: set(stop.moved(by: -1)); return .handled      // right is closer, like the plus button
            case .leftArrow, .downArrow: set(stop.moved(by: 1)); return .handled
            case .home: set(.closeUp); return .handled
            case .end: set(.bigPicture); return .handled
            default: return .ignored
            }
        }
    }

    private func stepButton(_ symbol: String, label: String, off: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 22, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.hoverFill(radius: 11))
        .foregroundStyle(off ? Color.secondary.opacity(0.5) : Color.primary)
        .disabled(off)
        .help(label)
        .accessibilityLabel(label)
    }
}
