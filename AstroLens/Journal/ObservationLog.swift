import Foundation
import SwiftData
import CoreLocation

/// SwiftData-backed implementation of the journal. Owned by the Journal module.
///
/// Logging policy:
///  • A *session* is one night out. We reuse the most recent session while it is
///    still "live" — meaning it has not been explicitly ended and its last
///    activity was within `sessionGap` (~6 hours). Otherwise we start a fresh one.
///  • When a new session is created we kick off a one-shot location grab and
///    reverse-geocode in the background, stamping the result onto the session
///    when it arrives. Logging never blocks on location.
///  • Consecutive logs of the *same* star within `dedupeWindow` are ignored so
///    re-opening the same detail sheet (which auto-logs on appear) doesn't spam
///    duplicate entries.
final class ObservationLog: ObservationLogging {

    private let modelContext: ModelContext
    private let location: LocationStamper

    /// Start a new session if the previous one's last activity is older than this.
    private let sessionGap: TimeInterval = 6 * 60 * 60   // ~6 hours
    /// Ignore a repeat log of the same star within this window.
    private let dedupeWindow: TimeInterval = 30           // seconds

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        self.location = LocationStamper()
    }

    // MARK: - ObservationLogging

    func log(_ star: Star, note: String?) {
        let session = currentSession()

        // Dedupe: skip if the most recent entry is the same star within the window.
        if let last = mostRecentEntry(in: session),
           last.starID == star.id,
           Date.now.timeIntervalSince(last.loggedAt) < dedupeWindow {
            // Already logged moments ago. If a note arrived this time and the
            // previous entry had none, enrich it rather than dropping the note.
            if let note, !note.isEmpty, (last.note ?? "").isEmpty {
                last.note = note
                try? modelContext.save()
            }
            return
        }

        let entry = ObservationEntry(snapshotting: star, note: note)
        entry.session = session
        session.entries.append(entry)
        modelContext.insert(entry)

        try? modelContext.save()
    }

    func sessions() -> [ObservationSession] {
        let descriptor = FetchDescriptor<ObservationSession>(
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    // MARK: - Session management

    /// Returns the live session, creating (and inserting + saving) a new one when
    /// the previous session has ended or gone cold.
    private func currentSession() -> ObservationSession {
        var descriptor = FetchDescriptor<ObservationSession>(
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        let latest = (try? modelContext.fetch(descriptor))?.first

        if let latest, isLive(latest) {
            return latest
        }
        return startNewSession()
    }

    private func isLive(_ session: ObservationSession) -> Bool {
        guard session.endedAt == nil else { return false }
        let lastActivity = lastActivityDate(of: session)
        return Date.now.timeIntervalSince(lastActivity) < sessionGap
    }

    /// The timestamp of the last entry, falling back to the session start.
    private func lastActivityDate(of session: ObservationSession) -> Date {
        session.entries.map(\.loggedAt).max() ?? session.startedAt
    }

    private func mostRecentEntry(in session: ObservationSession) -> ObservationEntry? {
        session.entries.max { $0.loggedAt < $1.loggedAt }
    }

    private func startNewSession() -> ObservationSession {
        let session = ObservationSession(skyConditions: Self.skyCondition(at: .now))
        modelContext.insert(session)
        try? modelContext.save()

        // Fire-and-forget location stamp; never blocks logging.
        location.stamp(into: session, context: modelContext)
        return session
    }

    /// Lightweight, time-of-day derived sky-conditions placeholder. The catalog
    /// has no weather data, so this is intentionally coarse.
    static func skyCondition(at date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch hour {
        case 5..<8:   return "Dawn twilight"
        case 8..<17:  return "Daytime"
        case 17..<20: return "Dusk twilight"
        default:      return "Clear night"
        }
    }
}

// MARK: - Location

/// One-shot CoreLocation helper. Grabs a single fix, reverse-geocodes it to a
/// place name, and stamps the result onto a session. Holds itself alive for the
/// duration of the request and releases when done. Failures are silent — a
/// session simply keeps `nil` location fields.
private final class LocationStamper: NSObject, CLLocationManagerDelegate {

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()

    /// Pending stamp target, kept until a fix resolves or fails.
    private var pending: (session: ObservationSession, context: ModelContext)?
    /// Retain self while a request is in flight.
    private var selfHold: LocationStamper?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func stamp(into session: ObservationSession, context: ModelContext) {
        pending = (session, context)
        selfHold = self

        let status = manager.authorizationStatus
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()   // delegate fires when resolved
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            finish()   // denied / restricted — leave location nil
        }
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .notDetermined:
            break   // still waiting on the user
        default:
            finish()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, let pending else { finish(); return }

        let coord = loc.coordinate
        // Stamp coordinates immediately; place name follows after geocoding.
        apply { session in
            session.latitude = coord.latitude
            session.longitude = coord.longitude
        }

        geocoder.reverseGeocodeLocation(loc) { [weak self] placemarks, _ in
            guard let self else { return }
            if let place = placemarks?.first {
                let name = [place.locality, place.administrativeArea, place.country]
                    .compactMap { $0 }
                    .first
                self.apply { $0.locationName = name }
            }
            self.finish()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish()
    }

    // MARK: Helpers

    /// Mutate the pending session on the main actor and persist.
    private func apply(_ mutate: @escaping (ObservationSession) -> Void) {
        guard let pending else { return }
        let session = pending.session
        let context = pending.context
        DispatchQueue.main.async {
            mutate(session)
            try? context.save()
        }
    }

    private func finish() {
        pending = nil
        selfHold = nil   // release self once the request completes
    }
}
