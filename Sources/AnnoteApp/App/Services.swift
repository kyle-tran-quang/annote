import Foundation
import CoreGraphics
import AnnoteCore

/// What the hotkey can save, decided by the frontmost app. Nothing is read until the hotkey fires (AGENTS.md: never poll the clipboard).
public enum SaveSource: Equatable, Sendable {
    case figma(FigmaLink)                  // frontmost app is Figma and the clipboard held a Figma link with node-id
    case screenshot(SelectionRequest)      // everything else
}

public struct SelectionRequest: Equatable, Sendable {
    /// The frontmost window when the hotkey was pressed. A drag takes app and window from here (PRD 5.3 point 5).
    public var frontApp: String, frontWindow: String
    /// False for a hot corner that fired within 2 s of the user typing (AGENTS.md: a pointer gesture must never swallow a sentence).
    /// The selection still works with the pointer. It does not become the key window, so keys keep going to the user's app. Esc still cancels it (a global key while it is up).
    public var takesKeyboard: Bool
    public init(frontApp: String, frontWindow: String, takesKeyboard: Bool = true) { self.frontApp = frontApp; self.frontWindow = frontWindow; self.takesKeyboard = takesKeyboard }
}

public struct Shot: Equatable, Sendable {
    public var png: Data
    public var app: String, window: String
    public var size: String               // "640 x 420"
    /// True when the person switched app or desktop before choosing (the selection stays up for that). The app, window and any
    /// Figma link read at the hotkey then describe what was in front when it began, not what is in the shot.
    public var leftFrontApp: Bool
    public init(png: Data, app: String, window: String, size: String, leftFrontApp: Bool = false) {
        self.png = png; self.app = app; self.window = window; self.size = size; self.leftFrontApp = leftFrontApp
    }
}

public enum CaptureOutcome: Equatable, Sendable {
    case saved(Shot)
    case cancelled                         // Esc, a click on nothing, or a click on Annote's own window. Saves nothing (PRD 5.3).
    case noPermission                      // Screen Recording is off
    case failed
}

/// What the app needs from the system. Each has a real implementation in Input/ and Capture/ and a fake in AnnoteChecks.
@MainActor public protocol Clipboard: AnyObject {
    func readString() -> String?
    func readImage() -> Data?
    func write(_ s: String)
    /// "Copy image" and "Copy image and note" (PRD 5.17). One pasteboard item with the PNG and, when given, the text. Written only when the
    /// user clicks a choice, and never read back. The default does nothing, so a fake that does not care need not implement it.
    func write(png: Data, text: String?)
}
public extension Clipboard {
    func readImage() -> Data? { nil }
    func write(png: Data, text: String?) {}
}
@MainActor public protocol FrontApp: AnyObject { var bundleID: String? { get }; var name: String { get }; var windowTitle: String { get } }
@MainActor public protocol ScreenCapture: AnyObject {
    /// Shows the selection (outline on hover, drag to draw) and returns when it ends. Esc and clicks on nothing give `.cancelled`.
    func select(_ req: SelectionRequest) async -> CaptureOutcome
    var hasPermission: Bool { get }
    func requestPermission()
    /// Clears this app's own Screen Recording entry, then asks again (owner, 2026-12-12: after an update the entry said off and the only fix was
    /// to remove the app in System Settings and add it back). Only called when there is no grant, so nothing working is lost.
    func resetPermission()
}
extension ScreenCapture { public func resetPermission() { requestPermission() } }
@MainActor public protocol HotkeyRegistrar: AnyObject {
    /// Registers the new combination BEFORE releasing the old one, so a failed attempt never leaves the user without a shortcut.
    func register(_ h: Hotkey, handler: @escaping () -> Void) -> HotkeyProblem?
    func unregister()
}
@MainActor public protocol SystemShortcutReader: AnyObject { func read() -> [SystemShortcut] }
@MainActor public protocol CornerReader: AnyObject { func read() -> [Corner: Int] }
public protocol Scheduler: AnyObject {
    @MainActor func after(_ seconds: Double, _ key: String, _ fire: @escaping @MainActor () -> Void)
    @MainActor func cancel(_ key: String)
}
