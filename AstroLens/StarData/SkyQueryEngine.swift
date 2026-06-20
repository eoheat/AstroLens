import Foundation

/// Concrete `StarQuerying` implementation backed by `HYGDatabase`.
///
/// Bootstrap policy
/// ----------------
/// `init()` must NOT block the main thread. It opens the SQLite store (cheap),
/// immediately seeds the curated bright-star set synchronously so the very first
/// query returns real stars, then kicks off the heavy full-CSV import (if a
/// bundled `hygdata_v3.csv` exists) on a background queue. Queries served before
/// the import finishes simply hit the curated rows; once the import completes the
/// same table holds the full ~120k catalog. We never crash on a missing DB,
/// missing CSV, or malformed CSV.
///
/// Cone query & RA wraparound
/// --------------------------
/// `starsInCone` does a coarse, index-backed box prefilter then refines with a
/// true great-circle angular-distance test (haversine on the celestial sphere),
/// so the result is a real cone rather than a rectangle.
///
/// RA wraps at 24h == 0h. A cone centered near the boundary (e.g. RA 23.5h with a
/// wide radius) spans across 0h. We widen the RA window by
/// `radiusDeg / cos(dec)` (in hours) to keep the box a true superset of the cone,
/// and when that window crosses 0h or 24h we split it into TWO range queries
/// ([lo,24] ∪ [0,hi]) and union the results. Near the celestial poles the RA
/// window blows up (cos(dec) → 0), so above |dec| 80° we drop the RA constraint
/// entirely and filter on dec alone — correct, and still cheap because so few
/// rows live near the poles.
///
/// Performance target
/// ------------------
/// < 16 ms (one display frame) for a typical ~15° cone. The dec index plus the
/// RA box keeps the haversine refinement to a few hundred candidate rows even
/// against the full catalog.
final class SkyQueryEngine: StarQuerying {

    private let db: HYGDatabase
    /// Serializes the one-time background import so we never import twice.
    private let importQueue = DispatchQueue(label: "com.astrolens.hyg.import", qos: .utility)

    /// Composition-root entry point: no arguments, never blocks, never crashes.
    init() {
        // Opening the store and seeding the curated set are both cheap (~120
        // inserts). If even that fails we fall back to an in-memory seeded store
        // so the app still has stars.
        let database: HYGDatabase
        do {
            database = try HYGDatabase()
            try? database.seedCuratedIfEmpty()
        } catch {
            // On-disk open failed (sandbox/disk issue). Fall back to an
            // in-memory seeded store so the app still shows the curated stars.
            database = Self.inMemoryFallback()
        }
        self.db = database

        // Heavy full-catalog import off the main thread. We just seeded the
        // curated set synchronously, so this explicitly upgrades curated → full
        // catalog when a bundled CSV is present (guarded so it runs only once).
        importQueue.async { [db] in
            try? db.importFullCatalogIfAvailable()
        }
    }

    /// Last-resort in-memory store so `init` can never throw. An anonymous
    /// in-memory SQLite DB only fails to open under catastrophic conditions, at
    /// which point the app cannot run regardless.
    private static func inMemoryFallback() -> HYGDatabase {
        // swiftlint:disable:next force_try
        return try! HYGDatabase.inMemorySeeded()
    }

    // MARK: - StarQuerying

    func star(id: Int) -> Star? {
        db.star(id: id)
    }

    /// True cone of stars within `radiusDeg` of (ra, dec). Handles RA
    /// wraparound and refines a box prefilter with haversine angular distance.
    func starsInCone(ra raHours: Double, dec decDeg: Double, radiusDeg: Double) -> [Star] {
        let radius = max(0, radiusDeg)

        // --- Dec box: simple clamp, no wraparound on declination. ---
        let decLo = max(-90, decDeg - radius)
        let decHi = min(90, decDeg + radius)

        // --- RA box, widened by 1/cos(dec) to remain a superset of the cone. ---
        // Use the dec nearest the equator within the box for the widest (safest)
        // RA span; cos shrinks toward the poles so the equator-side edge needs the
        // most RA padding.
        let nearestEquatorDec = (decLo <= 0 && decHi >= 0) ? 0 : min(abs(decLo), abs(decHi))
        let cosDec = cos(nearestEquatorDec * .pi / 180)

        let candidates: [Star]
        if abs(decDeg) >= 80 || cosDec < 0.18 {
            // Polar cap: RA window is unreliable/huge. Filter on dec alone.
            candidates = db.stars(decBetween: decLo, and: decHi)
        } else {
            // RA half-width in hours (24h == 360°, so 15° per hour).
            let raHalfWidthHours = (radius / cosDec) / 15.0
            if raHalfWidthHours >= 12 {
                // Window covers the whole circle; just use the dec band.
                candidates = db.stars(decBetween: decLo, and: decHi)
            } else {
                var lo = raHours - raHalfWidthHours
                var hi = raHours + raHalfWidthHours
                if lo < 0 || hi >= 24 {
                    // Wraparound: normalize and split into two ranges.
                    lo = (lo.truncatingRemainder(dividingBy: 24) + 24).truncatingRemainder(dividingBy: 24)
                    hi = (hi.truncatingRemainder(dividingBy: 24) + 24).truncatingRemainder(dividingBy: 24)
                    // After normalization a wrapping window has lo > hi.
                    let part1 = db.stars(inRA: lo...24.0, dec: decLo...decHi)
                    let part2 = db.stars(inRA: 0.0...hi, dec: decLo...decHi)
                    candidates = part1 + part2
                } else {
                    candidates = db.stars(inRA: lo...hi, dec: decLo...decHi)
                }
            }
        }

        // --- Refine: keep only true cone members via great-circle distance. ---
        return candidates.filter {
            Self.angularDistanceDeg(ra1: raHours, dec1: decDeg, ra2: $0.ra, dec2: $0.dec) <= radius
        }
    }

    // MARK: - Angular distance (haversine on the celestial sphere)

    /// Great-circle angular separation in degrees between two equatorial points.
    /// `ra` in hours, `dec` in degrees. Haversine is numerically stable for the
    /// small separations a cone query deals with.
    ///
    /// Sanity checks:
    ///   - (0h, 0°) ↔ (0h, 0°) = 0°
    ///   - (0h, 0°) ↔ (6h, 0°) = 90°
    ///   - (23.5h, 0°) ↔ (0.5h, 0°) = 15°  (wraparound across 0h, NOT 345°)
    static func angularDistanceDeg(ra1: Double, dec1: Double, ra2: Double, dec2: Double) -> Double {
        let deg = Double.pi / 180
        let a1 = ra1 * 15 * deg   // hours → degrees → radians
        let a2 = ra2 * 15 * deg
        let d1 = dec1 * deg
        let d2 = dec2 * deg

        let dRa = a2 - a1
        let dDec = d2 - d1
        let h = sin(dDec / 2) * sin(dDec / 2)
            + cos(d1) * cos(d2) * sin(dRa / 2) * sin(dRa / 2)
        let c = 2 * asin(min(1, sqrt(h)))
        return c / deg
    }
}
