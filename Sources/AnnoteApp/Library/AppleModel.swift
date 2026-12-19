import Foundation
import AnnoteCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The model that ships with macOS 26 and later (Apple Intelligence). Nothing to download, nothing to install, and the notes never leave
/// this Mac. It is one source among several (PRD 5.12), never the only one.
///
/// Weak linked: Annote still runs on macOS 14 and 15, where this reports `.notFound` and is never offered. Every touch of the framework
/// is behind `#available(macOS 26.0, *)`.
///
/// VERIFIED 2026-12-17 on this Mac (macOS 27.3, Apple M4 Max): availability reads `available`, the context is 8192 tokens, a question
/// built the way Ask builds it was answered in 0.4 to 1.9 seconds, and a binary built for macOS 14.0 linked the framework as weak and ran.
/// UNVERIFIED: macOS 26 (the SDK's own fallback says 4096 tokens there, which the character cap below assumes), an 8 GB Mac, a language
/// other than English, and what a guardrail refusal does to a blunt note.
public struct AppleModel: ModelBackend {
    public var runtime: ModelRuntime { .apple }
    /// The name shown in Settings and kept as the chosen model.
    public static let modelName = "Apple Intelligence"
    /// Asked by the check. The real answer needs the framework, so a check can replace it.
    private let reader: @Sendable () -> Availability

    public enum Availability: Equatable, Sendable {
        case ready(contextTokens: Int)
        case unsupportedMacOS          // older than macOS 26, or no framework
        case notEligible               // this Mac cannot run it
        case notEnabled                // eligible, and turned off in System Settings
        case notReady                  // still downloading its files
    }

    public init(reader: @escaping @Sendable () -> Availability = AppleModel.systemAvailability) { self.reader = reader }

    @Sendable public static func systemAvailability() -> Availability {
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *) else { return .unsupportedMacOS }
        let m = SystemLanguageModel.default
        switch m.availability {
        case .available: return .ready(contextTokens: m.contextSize)
        case .unavailable(.deviceNotEligible): return .notEligible
        case .unavailable(.appleIntelligenceNotEnabled): return .notEnabled
        case .unavailable(.modelNotReady): return .notReady
        case .unavailable: return .notReady
        }
        #else
        return .unsupportedMacOS
        #endif
    }

    public func state(installed: Bool) async -> LocalModelState {
        switch reader() {
        case .ready: .ready([LocalModelInfo(name: Self.modelName)])
        case .notEnabled: .appleOff
        case .notReady: .appleDownloading
        case .unsupportedMacOS, .notEligible: .notFound
        }
    }

    /// Measured 2026-12-17 on this Mac: 12,000 plain English characters were 5,432 tokens and 12,000 mixed-script, number-heavy ones were
    /// 6,925, so the worst case is 0.58 tokens a character. 800 tokens are kept back for the instructions (about 250), the question and the
    /// answer (about 120 words). 0.6 is used, a little over the worst measured case. Never more than Ask's own cap, never less than 1,500.
    public static func characters(forContextTokens t: Int) -> Int { max(1_500, min(Ask.contextMax, Int(Double(t - 800) / 0.6))) }

    public func contextCharacters() async -> Int {
        if case .ready(let t) = reader() { return Self.characters(forContextTokens: t) }
        return Ask.contextMax
    }

    public func chat(model: String, system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        guard #available(macOS 26.0, *) else { throw LocalModelError.unreachable }
        guard case .ready = reader() else { throw LocalModelError.unreachable }
        let session = LanguageModelSession(model: .default, instructions: system)
        do {
            let r = try await session.respond(to: user, options: GenerationOptions(temperature: 0))
            return r.content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch is CancellationError { throw CancellationError()
        } catch { throw LocalModelError.badAnswer }
        #else
        throw LocalModelError.unreachable
        #endif
    }

    /// Ask's wording for this model. Apple's model follows the same instructions as the others once the log is split into Saved from, Note and
    /// On screen (tested 2026-12-17 on the owner's real project: story, why, find and follow-up requests). Before that split it copied a line
    /// back and said "the notes do not say" about a screenshot it could describe, so the shared text is used as it is.
    public var systemPrompt: String { Self.system }
    public static let system = Ask.system
}
