import SwiftUI

/// The "Ask" tab: a streaming Q&A panel grounded in the tapped star.
///
/// Consumes the `StarChatProviding` async stream, appending tokens to the
/// displayed answer as they arrive. Offers example questions, a streaming
/// indicator, inline error handling, and a subtle offline note when no API key
/// is configured (responses are then canned/mocked but the UI still works).
struct ClaudeQAView: View {
    let star: Star
    let chat: StarChatProviding

    @State private var question: String = ""
    @State private var answer: String = ""
    @State private var isStreaming = false
    @State private var errorMessage: String?
    @State private var streamTask: Task<Void, Never>?
    @FocusState private var inputFocused: Bool

    init(star: Star, chat: StarChatProviding) {
        self.star = star
        self.chat = chat
    }

    /// True when the injected chat is a ClaudeClient with no key configured.
    /// Other providers (mocks) are treated as "online" — they always respond.
    private var isOffline: Bool {
        if let client = chat as? ClaudeClient { return !client.hasAPIKey }
        return false
    }

    private let examples = [
        "Why is this star so much larger than the Sun?",
        "How long will it live?",
        "What makes its color?",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                if isOffline { offlineNote }
                if answer.isEmpty && !isStreaming && errorMessage == nil {
                    examplesSection
                } else {
                    answerCard
                }
                if let errorMessage { errorCard(errorMessage) }
                Spacer(minLength: DS.Space.xl)
            }
            .padding(DS.Space.xl)
        }
        .safeAreaInset(edge: .bottom) { inputBar }
        .background(DS.Color.background)
        .onDisappear { streamTask?.cancel() }
    }

    // MARK: Sections

    private var offlineNote: some View {
        HStack(alignment: .top, spacing: DS.Space.sm) {
            Image(systemName: "wifi.slash")
                .font(DS.Font.caption)
                .foregroundStyle(DS.Color.textTertiary)
            Text("Offline mode — responses are canned. Add a Claude API key (Keychain, the CLAUDE_API_KEY environment variable, or an Info.plist ClaudeAPIKey entry) for real, grounded answers.")
                .font(DS.Font.caption)
                .foregroundStyle(DS.Color.textTertiary)
        }
        .padding(DS.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Color.surface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).stroke(DS.Color.hairline, lineWidth: 1))
    }

    private var examplesSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.md) {
            Text("ASK ABOUT \(star.displayName.uppercased())")
                .font(DS.Font.dataCaption)
                .foregroundStyle(DS.Color.textTertiary)
            ForEach(examples, id: \.self) { example in
                Button {
                    question = example
                    ask()
                } label: {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: "sparkle")
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Color.accent)
                        Text(example)
                            .font(DS.Font.body)
                            .foregroundStyle(DS.Color.textPrimary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(DS.Space.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Color.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).stroke(DS.Color.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var answerCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    Image(systemName: "sparkle")
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Color.accent)
                    Text("ANSWER")
                        .font(DS.Font.dataCaption)
                        .foregroundStyle(DS.Color.textTertiary)
                    if isStreaming {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(DS.Color.accent)
                    }
                    Spacer()
                }
                Text(answer.isEmpty && isStreaming ? "Thinking…" : answer)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: DS.Space.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(DS.Font.caption)
                .foregroundStyle(DS.Color.danger)
            Text(message)
                .font(DS.Font.caption)
                .foregroundStyle(DS.Color.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(DS.Space.md)
        .background(DS.Color.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: DS.Radius.sm))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).stroke(DS.Color.danger.opacity(0.4), lineWidth: 1))
    }

    private var inputBar: some View {
        HStack(spacing: DS.Space.sm) {
            TextField("Ask about this star…", text: $question, axis: .vertical)
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textPrimary)
                .focused($inputFocused)
                .lineLimit(1...4)
                .padding(.horizontal, DS.Space.md)
                .padding(.vertical, DS.Space.sm)
                .background(DS.Color.surfaceHi, in: RoundedRectangle(cornerRadius: DS.Radius.md))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).stroke(DS.Color.hairline, lineWidth: 1))
                .onSubmit(ask)
                .submitLabel(.send)

            Button(action: ask) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(canSend ? DS.Color.accent : DS.Color.textTertiary)
            }
            .disabled(!canSend)
        }
        .padding(DS.Space.md)
        .background(.ultraThinMaterial)
        .overlay(Divider().overlay(DS.Color.hairline), alignment: .top)
    }

    // MARK: Actions

    private var canSend: Bool {
        !isStreaming && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func ask() {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isStreaming else { return }

        inputFocused = false
        errorMessage = nil
        answer = ""
        isStreaming = true

        streamTask?.cancel()
        streamTask = Task {
            do {
                for try await token in chat.streamAnswer(to: trimmed, about: star) {
                    if Task.isCancelled { break }
                    answer += token
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            isStreaming = false
        }
        // Clear the field once the question has been dispatched.
        question = ""
    }
}

#Preview {
    // ClaudeClient with no key runs in offline/canned mode, so the preview works.
    ClaudeQAView(star: .betelgeuse, chat: ClaudeClient())
        .preferredColorScheme(.dark)
}
