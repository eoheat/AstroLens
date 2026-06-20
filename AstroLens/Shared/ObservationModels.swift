import Foundation
import SwiftData

/// A night out: a group of observations made in one sitting.
/// SwiftData-backed so it is the single source of truth shared between the
/// Journal module (which writes it) and any module that reads sessions.
@Model
final class ObservationSession {
    var id: UUID
    var startedAt: Date
    var endedAt: Date?
    /// Reverse-geocoded place name captured at session start, when available.
    var locationName: String?
    var latitude: Double?
    var longitude: Double?
    /// Free-text or derived sky conditions, e.g. "Clear, bright Moon".
    var skyConditions: String?

    @Relationship(deleteRule: .cascade, inverse: \ObservationEntry.session)
    var entries: [ObservationEntry]

    init(
        id: UUID = UUID(),
        startedAt: Date = .now,
        endedAt: Date? = nil,
        locationName: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        skyConditions: String? = nil,
        entries: [ObservationEntry] = []
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.locationName = locationName
        self.latitude = latitude
        self.longitude = longitude
        self.skyConditions = skyConditions
        self.entries = entries
    }
}

/// One logged star. Per the brief: store the catalog id plus a snapshot of the
/// fields that mattered, not the whole Star blob redundantly.
@Model
final class ObservationEntry {
    var id: UUID
    var loggedAt: Date

    // Snapshot — enough to render a list row and re-resolve the full Star.
    var starID: Int
    var starName: String
    var spectralClass: String
    var constellation: String?
    var magnitude: Double

    /// Which detail tabs the user actually looked at, e.g. ["Overview","Physics"].
    var viewedTabs: [String]
    var note: String?

    var session: ObservationSession?

    init(
        id: UUID = UUID(),
        loggedAt: Date = .now,
        starID: Int,
        starName: String,
        spectralClass: String,
        constellation: String? = nil,
        magnitude: Double,
        viewedTabs: [String] = [],
        note: String? = nil,
        session: ObservationSession? = nil
    ) {
        self.id = id
        self.loggedAt = loggedAt
        self.starID = starID
        self.starName = starName
        self.spectralClass = spectralClass
        self.constellation = constellation
        self.magnitude = magnitude
        self.viewedTabs = viewedTabs
        self.note = note
        self.session = session
    }

    convenience init(snapshotting star: Star, viewedTabs: [String] = [], note: String? = nil) {
        self.init(
            starID: star.id,
            starName: star.displayName,
            spectralClass: star.spectralClass,
            constellation: star.constellation,
            magnitude: star.magnitude,
            viewedTabs: viewedTabs,
            note: note
        )
    }
}
