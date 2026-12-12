import Foundation
import Speech
import AVFoundation

/// Speech Recognition and Microphone, as one thing, for first run's permissions step (owner, 2026-12-12). Dictation needs both, so the step
/// shows one row and asks for both. Nothing is asked until the person presses Allow. Replaceable, so the checks never reach the real prompts.
@MainActor protocol VoiceAccess: AnyObject {
    /// False in a build with no Info.plist usage strings (a bare SwiftPM run). Asking there would end the process, so the row is not drawn.
    var isAvailable: Bool { get }
    /// Both are allowed.
    var isGranted: Bool { get }
    /// macOS will not show its prompt again for one of them: it was refused, or a profile blocks it. The way out is System Settings.
    var isRefused: Bool { get }
    /// The System Settings pane for whichever one was refused.
    var refusedPane: URL? { get }
    /// Shows macOS's own prompts, the ones that have not been answered yet.
    func request() async
}

/// ASSUMED, not run here (no permission can be granted from this shell): the status reads, and that `requestAuthorization` shows the prompt
/// from a menu bar app with no key window. The same calls `Dictation` makes at first use.
@MainActor final class SystemVoiceAccess: VoiceAccess {
    var isAvailable: Bool { Dictation.hasUsageStrings() }
    var isGranted: Bool { speech == .authorized && mic == .authorized }
    var isRefused: Bool { speechRefused || micRefused }
    var refusedPane: URL? { SettingsLogic.privacyPane(speechRefused ? "Privacy_SpeechRecognition" : "Privacy_Microphone") }
    func request() async {
        guard isAvailable else { return }
        _ = await Dictation.authorize()
    }

    private var speech: SFSpeechRecognizerAuthorizationStatus { SFSpeechRecognizer.authorizationStatus() }
    private var mic: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    private var speechRefused: Bool { let s = speech; return s == .denied || s == .restricted }
    private var micRefused: Bool { let m = mic; return m == .denied || m == .restricted }
}
