import Foundation
import CoreGraphics

/// Streaming Q&A dependency, owned/implemented by the AI module.
protocol StarChatProviding {
    /// Streams the answer token-by-token. Throwing stream so the UI can show errors.
    func streamAnswer(to question: String, about star: Star) -> AsyncThrowingStream<String, Error>
}

/// Dependency container — the composition root injects this once and every
/// module reads its collaborators from here. No global singletons; pass this
/// down through the SwiftUI environment.
final class AppServices: ObservableObject {
    let starQuery: StarQuerying
    let planetQuery: PlanetQuerying
    let logger: ObservationLogging
    let chat: StarChatProviding
    /// Set by the AR view once its session is live. Other modules treat nil as
    /// "AR not active".
    weak var alignment: SkyAlignmentProvider?

    init(
        starQuery: StarQuerying,
        planetQuery: PlanetQuerying,
        logger: ObservationLogging,
        chat: StarChatProviding,
        alignment: SkyAlignmentProvider? = nil
    ) {
        self.starQuery = starQuery
        self.planetQuery = planetQuery
        self.logger = logger
        self.chat = chat
        self.alignment = alignment
    }

    /// Fully-mocked services for previews and offline development.
    static var preview: AppServices {
        AppServices(
            starQuery: MockStarQuery(),
            planetQuery: MockPlanetQuery(),
            logger: MockLogger(),
            chat: MockChat()
        )
    }
}

// MARK: - Mocks (also serve as each module's "build against me first" stub)

/// Returns fixtures and a synthetic cone of stars around any point.
struct MockStarQuery: StarQuerying {
    var stars: [Star] = Star.fixtures
    func star(id: Int) -> Star? { stars.first { $0.id == id } }
    func starsInCone(ra: Double, dec: Double, radiusDeg: Double) -> [Star] { stars }
}

/// Returns the offline-fallback Saturn so previews and offline runs render the
/// planet overlay without hitting the network.
struct MockPlanetQuery: PlanetQuerying {
    var position: SaturnPosition = .offlineFallback
    func saturnPosition() async throws -> SaturnPosition { position }
}

/// In-memory journal; resets each launch.
final class MockLogger: ObservationLogging {
    private var session = ObservationSession(skyConditions: "Clear (mock)")
    func log(_ star: Star, note: String?) {
        session.entries.append(ObservationEntry(snapshotting: star, note: note))
    }
    func sessions() -> [ObservationSession] { [session] }
}

/// Streams a canned answer so the Ask tab works fully offline.
struct MockChat: StarChatProviding {
    func streamAnswer(to question: String, about star: Star) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let canned = "\(star.displayName) is a \(star.parsedSpectralType.label) star. " +
                "This is a mocked response — wire up the Claude API to get real, grounded answers about your question: \"\(question)\""
            Task {
                for word in canned.split(separator: " ") {
                    continuation.yield(String(word) + " ")
                    try? await Task.sleep(nanoseconds: 35_000_000)
                }
                continuation.finish()
            }
        }
    }
}
