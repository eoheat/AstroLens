import SwiftUI
import SwiftData

@main
struct AstroLensApp: App {
    /// SwiftData store for the journal.
    let modelContainer: ModelContainer
    @StateObject private var services: AppServices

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
        let logger = ObservationLog(modelContext: container.mainContext)
        let chat = ClaudeClient()
        _services = StateObject(wrappedValue: AppServices(
            starQuery: query, logger: logger, chat: chat
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(services)
                .modelContainer(modelContainer)
                .preferredColorScheme(.dark)
                .tint(DS.Color.accent)
        }
    }
}

/// Root navigation: the live Sky view and the Journal.
struct RootView: View {
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            SkyARView()
                .tabItem { Label("Sky", systemImage: "camera.viewfinder") }
                .tag(0)
            JournalView()
                .tabItem { Label("Journal", systemImage: "book.closed") }
                .tag(1)
        }
        .tint(DS.Color.accent)
    }
}
