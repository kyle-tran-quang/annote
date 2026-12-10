import Foundation

// Feedback (owner, 2026-12-10). The third network call, after Figma and the update check (AGENTS.md "Non-negotiables").
// It runs only when the person presses Send in Settings, never in the background. It is one POST of JSON to the owner's Formspree form,
// and the body holds the message, the optional reply email and a label saying it came from the app. Nothing else: no version, no
// project names, no item content. (URLSession adds its own User-Agent header to any request, as it does for the update check.)
//
// Everything here is pure or takes a `transport`, so AnnoteChecks runs it with no network.
// VERIFIED 2026-12-10 from a shell: this exact body, with Accept and Content-Type "application/json", answers 200 `{"ok":true,...}`, and a
// malformed `email` answers 422 with `TYPE_EMAIL`. UNVERIFIED: the free plan's 50 submissions a month, which is Formspree's published
// limit at the time of writing. Past it, Send fails and the person sees `Words.feedbackFailed`.
// Keep the form id in step with `index.html`, which posts to the same form.

public enum FeedbackResult: Equatable, Sendable {
    case sent
    /// Nothing typed. The button is off in this state, so this is a guard, not something a person sees.
    case empty
    /// The reply email is not shaped like an address. Nothing was sent.
    case badEmail
    /// No network, a refused request or any answer that is not a success. The text stays in the field.
    case failed
}

/// One POST, answered with the HTTP status. Injected, so checks never touch a network.
public typealias FeedbackTransport = @Sendable (URL, Data) async throws -> Int

public enum Feedback {
    public static let endpoint = URL(string: "https://formspree.io/f/xeakevwo")!
    /// A long essay fits. Anything past this is cut as it is typed, and cut again here as a second guard.
    public static let maxLength = 5000

    /// The real transport. Refuses any address but the form's own. No cookies are kept: Formspree answers with one, and Annote has no use for it.
    public static func formspreeTransport(timeout: TimeInterval = 15) -> FeedbackTransport {
        return { url, body in
            guard url == endpoint else { throw URLError(.badURL) }
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            var req = URLRequest(url: url, timeoutInterval: timeout)
            req.httpMethod = "POST"
            req.httpBody = body
            req.httpShouldHandleCookies = false
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            let (_, resp) = try await URLSession(configuration: config).data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return http.statusCode
        }
    }

    /// An address shaped like name@host.tld. Formspree answers 422 for anything else, so this saves a trip and gives a clearer message.
    public static func validEmail(_ s: String) -> Bool {
        s.count <= 254 && s.range(of: "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$", options: .regularExpression) != nil
    }

    /// The JSON body. `email` is left out when empty. `_subject` is Formspree's own field for the mail's subject line.
    /// Keys are sorted so the same input gives the same bytes.
    public static func payload(message: String, email: String) -> Data? {
        let m = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
        var o = ["message": String(m.prefix(maxLength)), "source": "Annote app", "_subject": "Annote feedback (app)"]
        if !e.isEmpty { o["email"] = e }
        return try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])
    }

    public static func send(message: String, email: String, transport: FeedbackTransport) async -> FeedbackResult {
        let m = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !m.isEmpty else { return .empty }
        guard e.isEmpty || validEmail(e) else { return .badEmail }
        guard let body = payload(message: m, email: e),
              let code = try? await transport(endpoint, body), (200..<300).contains(code) else { return .failed }
        return .sent
    }
}
