import SwiftUI

/// Detail for a single logged observation. Shows the snapshot metadata captured
/// at log time and offers a jump back into the full physics sheet by resolving
/// the live `Star` from the catalog.
struct ObservationDetailView: View {
    let entry: ObservationEntry
    @EnvironmentObject private var services: AppServices
    @State private var resolvedStar: Star?
    @State private var showStarSheet = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                header
                metadataCard
                if let note = entry.note, !note.isEmpty {
                    noteCard(note)
                }
                if !entry.viewedTabs.isEmpty {
                    viewedTabsCard
                }
                viewPhysicsButton
                Spacer(minLength: DS.Space.xl)
            }
            .padding(DS.Space.xl)
        }
        .background(DS.Color.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .navigationTitle("Observation")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { resolvedStar = services.starQuery.star(id: entry.starID) }
        .sheet(isPresented: $showStarSheet) {
            if let star = resolvedStar {
                StarDetailSheet(star: star)
                    .environmentObject(services)
            }
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.starName)
                    .font(DS.Font.titleLarge)
                    .foregroundStyle(DS.Color.textPrimary)
                Spacer()
                SpectralBadge(spectralClass: entry.spectralClass)
            }
            if let constellation = entry.constellation {
                Text(constellation.uppercased())
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)
            }
        }
    }

    private var metadataCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                HStack {
                    DataPoint(label: "Logged", value: Self.dateFormatter.string(from: entry.loggedAt))
                    Spacer()
                    DataPoint(label: "Magnitude", value: String(format: "%.2f", entry.magnitude))
                }
                if let session = entry.session {
                    Divider().overlay(DS.Color.hairline)
                    HStack(alignment: .top) {
                        DataPoint(label: "Location", value: session.locationName ?? coordinateString(session) ?? "Unknown")
                        Spacer()
                        if let sky = session.skyConditions {
                            DataPoint(label: "Sky", value: sky)
                        }
                    }
                }
            }
        }
    }

    private func noteCard(_ note: String) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                Text("NOTE")
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)
                Text(note)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textPrimary)
            }
        }
    }

    private var viewedTabsCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                Text("VIEWED")
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)
                HStack(spacing: DS.Space.sm) {
                    ForEach(entry.viewedTabs, id: \.self) { tab in
                        Text(tab)
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Color.textSecondary)
                            .padding(.horizontal, DS.Space.sm)
                            .padding(.vertical, DS.Space.xs)
                            .background(DS.Color.surfaceHi, in: Capsule())
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var viewPhysicsButton: some View {
        if resolvedStar != nil {
            Button {
                showStarSheet = true
            } label: {
                HStack {
                    Image(systemName: "atom")
                    Text("View full physics")
                        .font(DS.Font.headline)
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(DS.Color.accent)
                .padding(DS.Space.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Color.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).stroke(DS.Color.accent.opacity(0.4), lineWidth: 1))
            }
        } else {
            Text("Full catalog data unavailable for this object.")
                .font(DS.Font.caption)
                .foregroundStyle(DS.Color.textTertiary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, DS.Space.md)
        }
    }

    // MARK: - Helpers

    private func coordinateString(_ session: ObservationSession) -> String? {
        guard let lat = session.latitude, let lon = session.longitude else { return nil }
        return String(format: "%.3f, %.3f", lat, lon)
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()
}

#Preview {
    let entry = ObservationEntry(
        snapshotting: .betelgeuse,
        viewedTabs: ["Overview", "Physics"],
        note: "Clearly visible reddish hue tonight, naked eye."
    )
    entry.session = ObservationSession(
        locationName: "Flagstaff, AZ",
        latitude: 35.198,
        longitude: -111.651,
        skyConditions: "Clear night"
    )
    return NavigationStack {
        ObservationDetailView(entry: entry)
    }
    .environmentObject(AppServices.preview)
}
