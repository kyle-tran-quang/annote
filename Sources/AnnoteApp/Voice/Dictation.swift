import Foundation
import Observation
import Speech
import AVFoundation

/// PRD 5.5. Voice dictation for the note field.
///
/// HARD RULE: recognition runs on the device. `requiresOnDeviceRecognition` is always true, and `start()` refuses
/// (state `.unavailable`) when the recognizer says it has no on-device model for the locale. There is no network path.
///
/// Nothing is requested at launch. Speech Recognition and Microphone permission are asked on the first `start()` only.
/// The state machine and the order of checks are written from the API documentation. Dictation itself, the permission
/// prompts and the on-device model have NOT been run (no permission can be granted from this shell).
/// What `MicBridge` needs. The real one is `Dictation`. A fake stands in for it in AnnoteChecks, because no microphone can be used there.
@MainActor public protocol Dictating: AnyObject {
    var state: Dictation.State { get }
    var text: String { get }
    func start()
    @discardableResult func stop() -> String
}

@MainActor @Observable
public final class Dictation: Dictating {
    public enum State: Equatable, Sendable { case idle, listening, denied, unavailable }

    /// Why the state is `.denied` or `.unavailable`, or why a session ended by itself. For the Library or a log. Never user content.
    public enum Problem: String, Sendable {
        case missingUsageStrings      // the process has no Info.plist with the two usage strings (a bare SwiftPM executable)
        case noRecognizer             // no recognizer for this locale or a locale with the same language
        case notAvailable             // the recognizer exists and says it is not available right now
        case noOnDeviceModel          // recognizer.supportsOnDeviceRecognition is false. We never fall back to the network
        case speechDenied             // Speech Recognition permission refused
        case microphoneDenied         // Microphone permission refused
        case restricted               // a profile or parental control blocks it
        case noInputDevice            // no microphone, or the input format is empty
        case engineFailed             // AVAudioEngine did not start, or its configuration changed (device unplugged)
        case recognitionFailed        // the recognizer ended with an error, for example it heard no speech
    }

    public private(set) var state: State = .idle
    /// The live transcript. Kept after the session ends and cleared by the next `start()`.
    public var text: String = ""
    public private(set) var problem: Problem?

    @ObservationIgnored private var session: Session?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    public init() {}

    // MARK: Start and stop

    /// Starts listening. Calling it while listening, or while a permission prompt is open, does nothing.
    public func start() {
        if state == .listening || pending != nil { return }
        generation += 1
        let gen = generation
        text = ""
        problem = nil
        state = .idle

        // 1. Without the two usage strings macOS ends the process on the first request, so look before asking.
        guard Self.hasUsageStrings() else { fail(.missingUsageStrings, .unavailable); return }
        // 2. On the device or not at all.
        let probe = Self.probe()
        guard let recognizer = probe.recognizer else { fail(.noRecognizer, .unavailable); return }
        guard probe.supportsOnDevice else { fail(.noOnDeviceModel, .unavailable); return }
        guard probe.isAvailable else { fail(.notAvailable, .unavailable); return }
        // 3. A Mac with no microphone cannot dictate. Say so before asking for permission.
        guard Self.hasInputDevice() else { fail(.noInputDevice, .unavailable); return }

        pending = Task { [weak self] in
            let denied = await Self.authorize()
            guard let self, gen == self.generation else { return }   // stop() or a newer start() came first
            self.pending = nil
            if let denied { self.fail(denied, .denied); return }
            self.listen(recognizer, gen)
        }
    }

    /// Ends the session and returns the transcript so far. Safe to call at any time and more than once.
    /// The last word may be missing: the call is synchronous and does not wait for the recognizer's final result.
    @discardableResult
    public func stop() -> String {
        generation += 1
        pending?.cancel()
        pending = nil
        session?.end()
        session = nil
        if state == .listening { state = .idle }
        return text
    }

    // MARK: Session

    private func listen(_ recognizer: SFSpeechRecognizer, _ gen: Int) {
        // The model can disappear while a permission prompt is open. Check again, never fall back.
        guard recognizer.supportsOnDeviceRecognition else { fail(.noOnDeviceModel, .unavailable); return }

        let s = Session()
        s.recognizer = recognizer         // ASSUMED: the task can fail if its recognizer is released first, so the session keeps it
        // A tap with a zero sample rate raises an Objective-C exception that Swift cannot catch. Check the format first.
        let format = s.engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { s.end(); fail(.noInputDevice, .unavailable); return }

        s.request.requiresOnDeviceRecognition = true
        s.request.shouldReportPartialResults = true
        s.request.taskHint = .dictation
        s.request.addsPunctuation = true

        s.engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format, block: Self.tapBlock(s.request))
        s.tapInstalled = true
        s.observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: s.engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.engineChanged(gen) }
        }
        s.task = recognizer.recognitionTask(with: s.request, resultHandler: Self.resultHandler { [weak self] text, isFinal, failed in
            Task { @MainActor in self?.received(gen, text, isFinal, failed) }
        })

        s.engine.prepare()
        do { try s.engine.start() } catch { s.end(); fail(.engineFailed, .unavailable); return }
        session = s
        state = .listening
    }

    private func received(_ gen: Int, _ t: String?, _ isFinal: Bool, _ failed: Bool) {
        guard gen == generation, state == .listening else { return }
        if let t { text = t }
        if isFinal || failed { finish(failed && !isFinal ? .recognitionFailed : nil) }
    }

    private func engineChanged(_ gen: Int) {
        guard gen == generation, state == .listening else { return }
        finish(.engineFailed)
    }

    /// The session ended by itself (final result, error, device change). The text stays. State goes back to idle.
    private func finish(_ why: Problem?) {
        generation += 1
        session?.end()
        session = nil
        problem = why
        state = .idle
    }

    private func fail(_ why: Problem, _ s: State) {
        generation += 1
        session?.end()
        session = nil
        pending = nil
        problem = why
        state = s
    }

    // MARK: Checks, also used by Diagnostics

    /// A bare SwiftPM executable has no Info.plist. The first microphone or speech request then ends the process.
    static func hasUsageStrings() -> Bool {
        ["NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"].allSatisfy { key in
            guard let s = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return false }
            return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    struct Probe {
        var locale: String
        var recognizer: SFSpeechRecognizer?
        var isAvailable: Bool
        var supportsOnDevice: Bool
        var supportedLocaleCount: Int
    }

    /// Reads, never requests. ASSUMED: creating a recognizer and reading `supportsOnDeviceRecognition` needs no permission.
    static func probe() -> Probe {
        let locale = Locale.current
        let supported = SFSpeechRecognizer.supportedLocales()
        // Locale.current can be a region variant the recognizer lacks (en_VN). Fall back to a supported locale with the same language.
        let recognizer = SFSpeechRecognizer(locale: locale)
            ?? supported.first(where: { $0.language.languageCode == locale.language.languageCode }).flatMap { SFSpeechRecognizer(locale: $0) }
        return Probe(locale: locale.identifier, recognizer: recognizer, isAvailable: recognizer?.isAvailable ?? false,
                     supportsOnDevice: recognizer?.supportsOnDeviceRecognition ?? false, supportedLocaleCount: supported.count)
    }

    static func hasInputDevice() -> Bool { AVCaptureDevice.default(for: .audio) != nil }

    /// Asks for Speech Recognition, then Microphone, only when macOS has not been asked yet. Returns why not, or nil.
    private nonisolated static func authorize() async -> Problem? {
        var speech = SFSpeechRecognizer.authorizationStatus()
        if speech == .notDetermined {
            speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        }
        switch speech {
        case .authorized: break
        case .restricted: return .restricted
        default: return .speechDenied
        }
        var mic = AVCaptureDevice.authorizationStatus(for: .audio)
        if mic == .notDetermined { mic = await AVCaptureDevice.requestAccess(for: .audio) ? .authorized : .denied }
        switch mic {
        case .authorized: return nil
        case .restricted: return .restricted
        default: return .microphoneDenied
        }
    }

    // These closures run on the audio thread and on the recognizer's queue. They are built in a nonisolated context on
    // purpose: a closure made inside this @MainActor class would be main-actor isolated and trap when called off the main thread.
    private nonisolated static func tapBlock(_ request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func resultHandler(_ deliver: @escaping @Sendable (String?, Bool, Bool) -> Void) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in deliver(result?.bestTranscription.formattedString, result?.isFinal ?? false, error != nil) }
    }

    /// The things that must be stopped together. `end()` can be called any number of times.
    private final class Session {
        let engine = AVAudioEngine()
        var recognizer: SFSpeechRecognizer?
        let request = SFSpeechAudioBufferRecognitionRequest()
        var task: SFSpeechRecognitionTask?
        var observer: NSObjectProtocol?
        var tapInstalled = false
        private var ended = false

        func end() {
            if ended { return }
            ended = true
            if let o = observer { NotificationCenter.default.removeObserver(o); observer = nil }
            if engine.isRunning { engine.stop() }
            if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
            request.endAudio()
            task?.cancel()
            task = nil
            recognizer = nil
        }
        deinit { end() }
    }
}
