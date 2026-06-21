import SwiftUI
import SwiftData

@main
struct AstroLensApp: App {
    /// SwiftData store for the journal.
    let modelContainer: ModelContainer
    @StateObject private var services: AppServices

    /// nil while the cinematic launch screen is showing. Once the user taps a
    /// nav button it is set and we cross-fade into the main tab UI.
    @State private var destination: LaunchDestination?

    init() {
        let container: ModelContainer
        do {
            container = try ModelContainer(
                for: ObservationSession.self, ObservationEntry.self
            )
        } catch {
            // A failed store is unrecoverable; surface it loudly in dev.
            fatalError("Failed to create SwiftData container: \(error)")
        }
        self.modelContainer = container

        // Composition root — wire the real implementations from each module.
        // Each falls back gracefully (mock data / canned responses) until its
        // backing resource (HYG import, API key) is available.
        let query = SkyQueryEngine()
        let planets = SaturnEphemeris()
        let logger = ObservationLog(modelContext: container.mainContext)
        let chat = ClaudeClient()
        _services = StateObject(wrappedValue: AppServices(
            starQuery: query, planetQuery: planets, logger: logger, chat: chat
        ))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let destination {
                    RootView(start: destination)
                        .transition(.opacity)
                } else {
                    LaunchView(onNavigate: { dest in
                        withAnimation(.easeInOut(duration: 0.5)) { destination = dest }
                    })
                    .transition(.opacity)
                }
            }
            .environmentObject(services)
            .modelContainer(modelContainer)
            .preferredColorScheme(.dark)
            .tint(DS.Color.accent)
        }
    }
}

/// Root navigation: the live Sky view, a featured Physics breakdown, and the
/// Journal. The launch screen lands the user on `start`'s tab.
struct RootView: View {
    @State private var tab: Int

    init(start: LaunchDestination = .sky) {
        _tab = State(initialValue: start.tabIndex)
    }

    var body: some View {
        TabView(selection: $tab) {
            SkyARView()
                .tabItem { Label("Sky", systemImage: "camera.viewfinder") }
                .tag(LaunchDestination.sky.tabIndex)
            JournalView()
                .tabItem { Label("Journal", systemImage: "book.closed") }
                .tag(LaunchDestination.journal.tabIndex)
            PhysicsHomeView()
                .tabItem { Label("Physics", systemImage: "atom") }
                .tag(LaunchDestination.physics.tabIndex)
        }
        .tint(DS.Color.accent)
    }
}

private extension LaunchDestination {
    /// Stable tab index for each launch destination. Sky/Journal keep their
    /// original positions; Physics is the new third tab.
    var tabIndex: Int {
        switch self {
        case .sky:     return 0
        case .journal: return 1
        case .physics: return 2
        }
    }
}

/// Standalone Physics tab. The physics views are built around a single star, so
/// we feature the Sun as the canonical example — it makes the launch screen's
/// "Physics" entry point meaningful without requiring a star to be selected first.
struct PhysicsHomeView: View {
    private let featured: Star = .sun

    var body: some View {
        NavigationStack {
            PhysicsTabView(star: featured)
                .background(DS.Color.background.ignoresSafeArea())
                .navigationTitle("Physics · The Sun")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}
