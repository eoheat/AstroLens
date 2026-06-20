import SwiftUI
import SwiftData

/// The observation logbook. A sparse, chronological feed of sessions (newest
/// first), each grouping the stars logged that night, topped by a small stats
/// summary. Reads the shared SwiftData store via `@Query`.
struct JournalView: View {
    @Query(sort: \ObservationSession.startedAt, order: .reverse)
    private var sessions: [ObservationSession]

    init() {}

    /// Only sessions that actually contain entries — empty shells (e.g. a session
    /// created but never logged into) are hidden from the logbook.
    private var populatedSessions: [ObservationSession] {
        sessions.filter { !$0.entries.isEmpty }
    }

    var body: some View {
        NavigationStack {
            Group {
                if populatedSessions.isEmpty {
                    emptyState
                } else {
                    content
                }
            }
            .background(DS.Color.background.ignoresSafeArea())
            .navigationTitle("Journal")
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Content

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                StatsSummaryView(sessions: populatedSessions)
                ForEach(populatedSessions) { session in
                    SessionSectionView(session: session)
                }
                Spacer(minLength: DS.Space.xl)
            }
            .padding(DS.Space.lg)
        }
    }

    private var emptyState: some View {
        VStack(spacing: DS.Space.md) {
            Image(systemName: "moon.stars")
                .font(.system(size: 48))
                .foregroundStyle(DS.Color.textTertiary)
            Text("No observations yet")
                .font(DS.Font.title)
                .foregroundStyle(DS.Color.textPrimary)
            Text("Stars you open in the sky get logged here automatically, grouped by night.")
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DS.Space.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Stats

/// Top-of-journal summary: total objects, spectral-class breakdown, and the
/// most-observed constellations.
private struct StatsSummaryView: View {
    let sessions: [ObservationSession]

    private var entries: [ObservationEntry] { sessions.flatMap(\.entries) }

    /// Count per Harvard class, in canonical O→M (plus edge cases) order.
    private var spectralBreakdown: [(SpectralType.HarvardClass, Int)] {
        var counts: [SpectralType.HarvardClass: Int] = [:]
        for entry in entries {
            let hClass = SpectralType(parsing: entry.spectralClass).harvardClass
            counts[hClass, default: 0] += 1
        }
        return SpectralType.HarvardClass.allCases
            .compactMap { cls in counts[cls].map { (cls, $0) } }
    }

    private var topConstellations: [(String, Int)] {
        var counts: [String: Int] = [:]
        for entry in entries {
            guard let c = entry.constellation, !c.isEmpty else { continue }
            counts[c, default: 0] += 1
        }
        return counts.sorted { lhs, rhs in
            lhs.value != rhs.value ? lhs.value > rhs.value : lhs.key < rhs.key
        }
        .prefix(3)
        .map { ($0.key, $0.value) }
    }

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.sm) {
                    Text("\(entries.count)")
                        .font(DS.Font.dataLarge)
                        .foregroundStyle(DS.Color.textPrimary)
                    Text(entries.count == 1 ? "object logged" : "objects logged")
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Color.textSecondary)
                    Spacer()
                    Text("\(sessions.count) \(sessions.count == 1 ? "session" : "sessions")")
                        .font(DS.Font.dataCaption)
                        .foregroundStyle(DS.Color.textTertiary)
                }

                if !spectralBreakdown.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Space.sm) {
                        Text("SPECTRAL CLASSES")
                            .font(DS.Font.dataCaption)
                            .foregroundStyle(DS.Color.textTertiary)
                        HStack(spacing: DS.Space.md) {
                            ForEach(spectralBreakdown, id: \.0) { cls, count in
                                HStack(spacing: DS.Space.xs) {
                                    Circle()
                                        .fill(DS.Color.spectral(cls))
                                        .frame(width: 10, height: 10)
                                    Text("\(cls.rawValue) \(count)")
                                        .font(DS.Font.data(13, weight: .medium))
                                        .foregroundStyle(DS.Color.textPrimary)
                                }
                            }
                        }
                    }
                }

                if !topConstellations.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Space.sm) {
                        Text("MOST OBSERVED")
                            .font(DS.Font.dataCaption)
                            .foregroundStyle(DS.Color.textTertiary)
                        ForEach(topConstellations, id: \.0) { name, count in
                            HStack {
                                Text(name)
                                    .font(DS.Font.body)
                                    .foregroundStyle(DS.Color.textPrimary)
                                Spacer()
                                Text("\(count)")
                                    .font(DS.Font.dataValue)
                                    .foregroundStyle(DS.Color.textSecondary)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Session section

/// One night's worth of observations: a date/place header and its entry rows.
private struct SessionSectionView: View {
    let session: ObservationSession

    /// Entries newest-first within the session.
    private var sortedEntries: [ObservationEntry] {
        session.entries.sorted { $0.loggedAt > $1.loggedAt }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(Self.dayFormatter.string(from: session.startedAt).uppercased())
                    .font(DS.Font.headline)
                    .foregroundStyle(DS.Color.textPrimary)
                HStack(spacing: DS.Space.sm) {
                    if let place = session.locationName {
                        Text(place)
                    }
                    if let sky = session.skyConditions {
                        if session.locationName != nil { Text("·") }
                        Text(sky)
                    }
                }
                .font(DS.Font.caption)
                .foregroundStyle(DS.Color.textTertiary)
            }
            .padding(.horizontal, DS.Space.xs)

            VStack(spacing: 0) {
                ForEach(Array(sortedEntries.enumerated()), id: \.element.id) { index, entry in
                    NavigationLink {
                        ObservationDetailView(entry: entry)
                    } label: {
                        EntryRowView(entry: entry)
                    }
                    .buttonStyle(.plain)
                    if index < sortedEntries.count - 1 {
                        Divider().overlay(DS.Color.hairline)
                            .padding(.leading, DS.Space.lg)
                    }
                }
            }
            .background(DS.Color.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).stroke(DS.Color.hairline, lineWidth: 1))
        }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d yyyy"
        return f
    }()
}

/// A single logged-star row in the logbook.
private struct EntryRowView: View {
    let entry: ObservationEntry

    var body: some View {
        HStack(spacing: DS.Space.md) {
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(entry.starName)
                    .font(DS.Font.headline)
                    .foregroundStyle(DS.Color.textPrimary)
                HStack(spacing: DS.Space.sm) {
                    if let constellation = entry.constellation {
                        Text(constellation)
                    }
                    Text("mag \(String(format: "%.2f", entry.magnitude))")
                }
                .font(DS.Font.caption)
                .foregroundStyle(DS.Color.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: DS.Space.xs) {
                SpectralBadge(spectralClass: entry.spectralClass)
                Text(Self.timeFormatter.string(from: entry.loggedAt))
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.Color.textTertiary)
        }
        .padding(DS.Space.lg)
        .contentShape(Rectangle())
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        return f
    }()
}

// MARK: - Preview

#Preview {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(
        for: ObservationSession.self, ObservationEntry.self,
        configurations: config
    )
    let context = container.mainContext

    // Tonight: three stars in Flagstaff.
    let tonight = ObservationSession(
        startedAt: .now.addingTimeInterval(-3_600),
        locationName: "Flagstaff, AZ",
        latitude: 35.198, longitude: -111.651,
        skyConditions: "Clear night"
    )
    context.insert(tonight)
    for (i, star) in [Star.betelgeuse, .sirius, .rigel].enumerated() {
        let e = ObservationEntry(snapshotting: star,
                                 viewedTabs: ["Overview", "Physics"],
                                 note: i == 0 ? "Bright and red." : nil)
        e.session = tonight
        tonight.entries.append(e)
        context.insert(e)
    }

    // A previous night with one entry.
    let lastWeek = ObservationSession(
        startedAt: .now.addingTimeInterval(-7 * 86_400),
        locationName: "Joshua Tree, CA",
        skyConditions: "Clear night"
    )
    context.insert(lastWeek)
    let prev = ObservationEntry(snapshotting: .sun)
    prev.session = lastWeek
    lastWeek.entries.append(prev)
    context.insert(prev)

    return JournalView()
        .modelContainer(container)
        .environmentObject(AppServices.preview)
}
