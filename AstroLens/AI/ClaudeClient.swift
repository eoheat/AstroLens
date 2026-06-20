import Foundation

/// Real `StarChatProviding` implementation backed by the Claude Messages API.
///
/// Streams answers token-by-token over SSE. The system prompt is grounded in the
/// tapped star's real catalog values so answers reference actual physics.
///
/// API key resolution (first non-empty wins):
///   1. Keychain  (service "com.astrolens.claude")
///   2. `CLAUDE_API_KEY` / `ANTHROPIC_API_KEY` process environment
///   3. `ClaudeAPIKey` entry in Info.plist (dev convenience only)
///
/// If no key is configured the stream falls back to a canned, star-aware reply
/// so the Ask tab works fully offline during development — it never throws an
/// opaque error or crashes.
final class ClaudeClient: StarChatProviding {

    // MARK: Configuration

    private let model = "claude-sonnet-4-6"
    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    private let anthropicVersion = "2023-06-01"
    private let maxTokens = 1024

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: API key

    /// True when a usable API key is configured through any source.
    var hasAPIKey: Bool { resolvedAPIKey() != nil }

    /// Persists `key` to the Keychain so future launches resolve it from there.
    /// Pass an empty/whitespace string to clear it.
    @discardableResult
    func storeAPIKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Keychain.delete()
        }
        return Keychain.store(trimmed)
    }

    /// Resolves the API key from Keychain → environment → Info.plist.
    private func resolvedAPIKey() -> String? {
        if let k = Keychain.read(), !k.isEmpty { return k }

        let env = ProcessInfo.processInfo.environment
        for name in ["CLAUDE_API_KEY", "ANTHROPIC_API_KEY"] {
            if let k = env[name]?.trimmingCharacters(in: .whitespacesAndNewlines), !k.isEmpty {
                return k
            }
        }

        if let k = Bundle.main.object(forInfoDictionaryKey: "ClaudeAPIKey") as? String {
            let trimmed = k.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }

        return nil
    }

    // MARK: StarChatProviding

    func streamAnswer(to question: String, about star: Star) -> AsyncThrowingStream<String, Error> {
        // No key → graceful offline stream. The UI stays functional.
        guard let apiKey = resolvedAPIKey() else {
            return offlineStream(to: question, about: star)
        }

        let request = makeRequest(apiKey: apiKey, question: question, star: star)

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: request)

                    if let http = response as? HTTPURLResponse,
                       !(200...299).contains(http.statusCode) {
                        // Collect the (small) error body to surface a useful message.
                        var body = ""
                        for try await line in bytes.lines { body += line }
                        throw ClaudeError.http(status: http.statusCode, body: body)
                    }

                    // Parse the SSE stream: each event is a sequence of lines; we
                    // only care about `data:` payloads carrying content_block_delta
                    // text. Lines may be `event:` / `data:` / blank separators.
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data:") else { continue }

                        let payload = line
                            .dropFirst("data:".count)
                            .trimmingCharacters(in: .whitespaces)
                        if payload.isEmpty || payload == "[DONE]" { continue }

                        guard let data = payload.data(using: .utf8),
                              let event = try? JSONDecoder().decode(SSEEvent.self, from: data)
                        else { continue }

                        switch event.type {
                        case "content_block_delta":
                            if let text = event.delta?.text, !text.isEmpty {
                                continuation.yield(text)
                            }
                        case "message_stop":
                            continuation.finish()
                            return
                        case "error":
                            throw ClaudeError.api(event.error?.message ?? "Unknown API error")
                        default:
                            break
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Request construction

    private func makeRequest(apiKey: String, question: String, star: Star) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")

        let body = RequestBody(
            model: model,
            max_tokens: maxTokens,
            stream: true,
            system: systemPrompt(for: star),
            messages: [.init(role: "user", content: question)]
        )
        request.httpBody = try? JSONEncoder().encode(body)
        return request
    }

    /// Grounds the model in this star's real catalog values. Nil fields are
    /// omitted so the prompt stays clean.
    private func systemPrompt(for star: Star) -> String {
        var facts: [String] = []
        facts.append("spectral class \(star.spectralClass)")
        facts.append("surface temperature \(formatted(star.effectiveTemperatureK)) K")
        if let l = star.luminosity { facts.append("luminosity \(formatted(l)) L☉") }
        if let r = star.radiusSolar { facts.append("radius \(formatted(r)) R☉") }
        if let m = star.massSolar { facts.append("mass \(formatted(m)) M☉") }
        facts.append("distance \(formatted(star.distanceLy)) ly")
        if let c = star.constellation, !c.isEmpty { facts.append("constellation \(c)") }

        return """
        You are an astrophysics tutor. Here is data for \(star.displayName): \
        \(facts.joined(separator: ", ")). Answer the user's question using real \
        physics and reference these actual values. Be concise.
        """
    }

    private func formatted(_ value: Double) -> String {
        if value == value.rounded() && abs(value) < 1e15 {
            return String(Int(value))
        }
        return String(format: "%g", value)
    }

    // MARK: Offline fallback

    /// Streams a canned, star-aware reply word-by-word — same spirit as MockChat,
    /// but it also explains how to enable real answers.
    private func offlineStream(to question: String, about star: Star) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let canned = """
            \(star.displayName) is a \(star.parsedSpectralType.label) star \
            (≈\(formatted(star.effectiveTemperatureK)) K, \
            \(formatted(star.distanceLy)) ly away). I'm running offline right now, \
            so this is a canned reply rather than a grounded analysis of your \
            question: "\(question)". Add a Claude API key to get real, physics-based \
            answers about this star.
            """
            let task = Task {
                for word in canned.split(separator: " ") {
                    if Task.isCancelled { break }
                    continuation.yield(String(word) + " ")
                    try? await Task.sleep(nanoseconds: 35_000_000)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Wire types

private struct RequestBody: Encodable {
    let model: String
    let max_tokens: Int
    let stream: Bool
    let system: String
    let messages: [Message]

    struct Message: Encodable {
        let role: String
        let content: String
    }
}

/// Minimal decoder for the SSE event shapes we consume.
private struct SSEEvent: Decodable {
    let type: String
    let delta: Delta?
    let error: APIError?

    struct Delta: Decodable {
        let type: String?
        let text: String?
    }

    struct APIError: Decodable {
        let type: String?
        let message: String?
    }
}

enum ClaudeError: LocalizedError {
    case http(status: Int, body: String)
    case api(String)

    var errorDescription: String? {
        switch self {
        case let .http(status, body):
            let detail = body.isEmpty ? "" : " — \(body)"
            return "Claude API request failed (HTTP \(status))\(detail)"
        case let .api(message):
            return "Claude API error: \(message)"
        }
    }
}
