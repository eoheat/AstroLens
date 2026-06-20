import Foundation
import GRDB

/// SQLite-backed star catalog (HYG v3) wrapped in a GRDB `DatabaseQueue`.
///
/// Two data sources, in priority order:
///   1. The full HYG catalog (`hygdata_v3.csv`, ~120k stars) if it has been
///      dropped into the app bundle. Parsed once, streaming line-by-line, into
///      the on-disk `stars` table. See `Resources/BrightStars.md` for how to
///      enable this.
///   2. A curated fallback of the ~120 brightest / best-known named stars,
///      embedded as a Swift array (`HYGDatabase.curatedStars`) with real,
///      hand-checked values. Used to seed the table when no CSV is bundled so
///      the app shows accurate stars on a phone immediately.
///
/// Derived astrophysics: the HYG catalog gives id, name, designation, position,
/// magnitudes, spectral class, distance and (sometimes) luminosity. Temperature,
/// radius and mass are *derived* from the spectral class via `SpectralType` plus
/// standard main-sequence relations so downstream modules can rely on them.
final class HYGDatabase {

    /// Underlying GRDB connection. Serialized writes, concurrent reads.
    private let dbQueue: DatabaseQueue

    /// File name of the full catalog, if shipped in the bundle.
    static let bundledCSVName = "hygdata_v3"

    // MARK: - Lifecycle

    /// Opens (or creates) the SQLite store at `url`. Pass nil for a temporary
    /// on-disk store in the caches directory (the normal app path). The schema
    /// is created if missing; data import/seeding is a separate explicit step
    /// (`bootstrap`) so callers control when the heavy work runs.
    init(url: URL? = nil) throws {
        let storeURL = try url ?? HYGDatabase.defaultStoreURL()
        var config = Configuration()
        config.readonly = false
        self.dbQueue = try DatabaseQueue(path: storeURL.path, configuration: config)
        try createSchemaIfNeeded()
    }

    /// In-memory store, used by previews/tests. Seeded immediately with the
    /// curated set.
    static func inMemorySeeded() throws -> HYGDatabase {
        let db = try HYGDatabase(inMemory: ())
        try db.seedCuratedIfEmpty()
        return db
    }

    private init(inMemory: Void) throws {
        self.dbQueue = try DatabaseQueue()  // anonymous in-memory db
        try createSchemaIfNeeded()
    }

    private static func defaultStoreURL() throws -> URL {
        let caches = try FileManager.default.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return caches.appendingPathComponent("hyg.sqlite")
    }

    // MARK: - Schema

    private func createSchemaIfNeeded() throws {
        try dbQueue.write { db in
            try db.create(table: "stars", ifNotExists: true) { t in
                t.column("id", .integer).primaryKey()
                t.column("name", .text)
                t.column("bf", .text)              // bayer/flamsteed designation
                t.column("con", .text)             // constellation abbreviation
                t.column("ra", .double).notNull()  // hours, 0..24
                t.column("dec", .double).notNull() // degrees, -90..90
                t.column("mag", .double).notNull() // apparent magnitude
                t.column("absmag", .double)        // absolute magnitude
                t.column("spect", .text)           // spectral class string
                t.column("dist", .double)          // distance in parsecs
                t.column("lum", .double)           // luminosity in L☉
            }
            // Indexes drive the cone query's coarse box filter.
            try db.create(index: "idx_stars_dec", on: "stars", columns: ["dec"], ifNotExists: true)
            try db.create(index: "idx_stars_ra", on: "stars", columns: ["ra"], ifNotExists: true)
        }
    }

    /// True when the table holds no rows.
    func isEmpty() throws -> Bool {
        try dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM stars") == 0
        }
    }

    func count() throws -> Int {
        try dbQueue.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM stars") ?? 0 }
    }

    // MARK: - Bootstrap (heavy; call OFF the main thread)

    /// Populate the store if it is empty. Prefers the bundled full CSV; falls
    /// back to the curated array. Idempotent and safe to call repeatedly — does
    /// nothing once the table has rows. This is the heavy step (streaming CSV
    /// parse of ~120k lines) and MUST run on a background thread.
    func bootstrap(bundle: Bundle = .main) throws {
        guard try isEmpty() else { return }
        if let csvURL = bundle.url(forResource: HYGDatabase.bundledCSVName, withExtension: "csv") {
            try importCSV(at: csvURL)
            // A malformed/empty CSV shouldn't leave the user with nothing.
            if try isEmpty() { try seedCuratedIfEmpty() }
        } else {
            try seedCuratedIfEmpty()
        }
    }

    /// Background upgrade path: if a full HYG CSV is bundled AND the store has
    /// not yet been populated from it, import it. The curated set may already be
    /// present (we seed it synchronously at launch); since curated rows use the
    /// same `id`s as the real catalog, `INSERT OR IGNORE` during import keeps the
    /// curated rows and adds the remaining ~120k. A one-row `meta` flag prevents
    /// re-importing on every launch.
    ///
    /// Safe to call on a background thread. No-op (and never throws to the
    /// caller's detriment) when no CSV is bundled or it has already been imported.
    func importFullCatalogIfAvailable(bundle: Bundle = .main) throws {
        guard let csvURL = bundle.url(forResource: HYGDatabase.bundledCSVName, withExtension: "csv") else {
            return  // No full catalog shipped; curated set stands.
        }
        guard try !fullCatalogImported() else { return }
        try importCSV(at: csvURL)
        try markFullCatalogImported()
    }

    private func fullCatalogImported() throws -> Bool {
        try dbQueue.write { db in
            try db.execute(sql: "CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)")
            return try Bool.fetchOne(db, sql: "SELECT 1 FROM meta WHERE key = 'fullCatalog'") ?? false
        }
    }

    private func markFullCatalogImported() throws {
        try dbQueue.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO meta (key, value) VALUES ('fullCatalog', '1')")
        }
    }

    /// Seed the curated bright-star set if (and only if) the table is empty.
    func seedCuratedIfEmpty() throws {
        guard try isEmpty() else { return }
        try dbQueue.write { db in
            for s in HYGDatabase.curatedStars {
                try db.execute(sql: """
                    INSERT OR REPLACE INTO stars (id, name, bf, con, ra, dec, mag, absmag, spect, dist, lum)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [
                        s.id, s.name, s.bayer, s.constellation, s.ra, s.dec,
                        s.magnitude, s.absMagnitude, s.spectralClass,
                        s.distanceLy / Self.lyPerParsec,  // store distance as parsecs (catalog units)
                        s.luminosity
                    ])
            }
        }
    }

    // MARK: - CSV import (streaming)

    /// Streaming line-by-line parse of the full HYG v3 CSV. We read the file in
    /// fixed-size chunks and split on newlines so we never materialize the whole
    /// 30MB+ file in memory. Inserts are batched in a single transaction.
    ///
    /// HYG v3 header (relevant columns):
    ///   id, hip, hd, hr, gl, bf, proper, ra, dec, dist, pmra, pmdec, rv,
    ///   mag, absmag, spect, ci, x, y, z, vx, vy, vz, rarad, decrad, ...,
    ///   lum, var, var_min, var_max, ...
    /// `ra` is in hours, `dec` in degrees, `dist` in parsecs, `lum` in L☉.
    private func importCSV(at url: URL) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var headerIndex: [String: Int]?
        var remainder = Data()
        let newline = UInt8(ascii: "\n")
        let chunkSize = 1 << 20  // 1 MiB

        try dbQueue.write { db in
            let insert = """
                INSERT OR IGNORE INTO stars (id, name, bf, con, ra, dec, mag, absmag, spect, dist, lum)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """
            let statement = try db.makeStatement(sql: insert)

            func process(line: String) throws {
                if line.isEmpty { return }
                let fields = HYGDatabase.parseCSVLine(line)
                guard let idx = headerIndex else {
                    // First non-empty line is the header.
                    var map: [String: Int] = [:]
                    for (i, name) in fields.enumerated() {
                        map[name.lowercased().trimmingCharacters(in: .whitespaces)] = i
                    }
                    headerIndex = map
                    return
                }
                guard let row = HYGDatabase.row(from: fields, header: idx) else { return }
                try statement.execute(arguments: [
                    row.id, row.name, row.bf, row.con, row.ra, row.dec,
                    row.mag, row.absmag, row.spect, row.dist, row.lum
                ])
            }

            while true {
                let chunk = handle.readData(ofLength: chunkSize)
                if chunk.isEmpty { break }
                remainder.append(chunk)
                while let nlRange = remainder.firstRange(of: [newline]) {
                    let lineData = remainder.subdata(in: remainder.startIndex..<nlRange.lowerBound)
                    remainder.removeSubrange(remainder.startIndex...nlRange.lowerBound)
                    if let line = String(data: lineData, encoding: .utf8) {
                        try process(line: line.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
                    }
                }
            }
            // Trailing line with no newline.
            if !remainder.isEmpty, let line = String(data: remainder, encoding: .utf8) {
                try process(line: line.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n")))
            }
        }
    }

    /// Minimal CSV field splitter. HYG v3 uses plain commas with no embedded
    /// quoted commas in the fields we read, but we still respect double quotes
    /// so a quoted proper name with a comma wouldn't corrupt the row.
    static func parseCSVLine(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == "," && !inQuotes {
                fields.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        fields.append(current)
        return fields
    }

    /// Pull a typed row out of a CSV field array using the header map.
    private struct RawRow {
        var id: Int; var name: String?; var bf: String?; var con: String?
        var ra: Double; var dec: Double; var mag: Double; var absmag: Double?
        var spect: String?; var dist: Double?; var lum: Double?
    }

    private static func row(from fields: [String], header: [String: Int]) -> RawRow? {
        func str(_ key: String) -> String? {
            guard let i = header[key], i < fields.count else { return nil }
            let v = fields[i].trimmingCharacters(in: .whitespaces)
            return v.isEmpty ? nil : v
        }
        func dbl(_ key: String) -> Double? { str(key).flatMap(Double.init) }

        guard let id = str("id").flatMap({ Int($0) }),
              let ra = dbl("ra"), let dec = dbl("dec"), let mag = dbl("mag")
        else { return nil }

        // Skip Sol (id 0) — it isn't a sky object we want in cone queries.
        if id == 0 { return nil }

        // Constellation from the trailing token of the Bayer/Flamsteed field,
        // e.g. "Alp CMa" -> "CMa". HYG has no dedicated con column in v3.
        let bf = str("bf")
        let con = bf?.split(separator: " ").last.map(String.init)

        return RawRow(
            id: id, name: str("proper"), bf: bf, con: con,
            ra: ra, dec: dec, mag: mag, absmag: dbl("absmag"),
            spect: str("spect"), dist: dbl("dist"), lum: dbl("lum"))
    }

    // MARK: - Queries

    /// Single star by HYG id.
    func star(id: Int) -> Star? {
        try? dbQueue.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM stars WHERE id = ?", arguments: [id])
                .map(Self.makeStar(from:))
        }
    }

    /// All stars whose RA falls in `raRange` (hours) and dec in `decRange`
    /// (degrees). RA is treated as a simple inclusive range here; the cone
    /// query above handles wraparound by issuing two queries. This is the
    /// index-backed coarse box; angular refinement happens in SkyQueryEngine.
    func stars(inRA raRange: ClosedRange<Double>, dec decRange: ClosedRange<Double>) -> [Star] {
        (try? dbQueue.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM stars
                WHERE dec BETWEEN ? AND ? AND ra BETWEEN ? AND ?
                """, arguments: [decRange.lowerBound, decRange.upperBound,
                                 raRange.lowerBound, raRange.upperBound])
                .map(Self.makeStar(from:))
        }) ?? []
    }

    /// Box query that does NOT constrain RA — used for the polar-cap case and
    /// for assembling wraparound results.
    func stars(decBetween lo: Double, and hi: Double) -> [Star] {
        (try? dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM stars WHERE dec BETWEEN ? AND ?",
                             arguments: [lo, hi])
                .map(Self.makeStar(from:))
        }) ?? []
    }

    // MARK: - Row → Star mapping

    static let lyPerParsec = 3.26156

    /// Map a DB row to the shared `Star`, deriving temperature/radius/mass from
    /// the spectral class when the catalog lacks them.
    static func makeStar(from row: Row) -> Star {
        let spect: String = row["spect"] ?? ""
        let distPc: Double? = row["dist"]
        let distLy = (distPc ?? 0) * lyPerParsec
        let lum: Double? = row["lum"]

        let derived = StellarDerivation(spectralClass: spect, luminosity: lum)

        return Star(
            id: row["id"],
            name: row["name"],
            bayer: row["bf"],
            constellation: row["con"],
            ra: row["ra"],
            dec: row["dec"],
            magnitude: row["mag"],
            absMagnitude: row["absmag"] ?? 0,
            spectralClass: spect,
            distanceLy: distLy,
            luminosity: lum ?? derived.luminosity,
            temperatureK: derived.temperatureK,
            radiusSolar: derived.radiusSolar,
            massSolar: derived.massSolar)
    }
}

// MARK: - Spectral-class → astrophysics derivation

/// Derives effective temperature, radius and mass from a spectral class string
/// using the shared `SpectralType` parser plus standard stellar relations.
///
/// Approach:
///   - Temperature comes straight from `SpectralType.estimatedTemperatureK`
///     (class + subclass interpolation).
///   - For **main-sequence** stars we use the well-known mass–luminosity and
///     mass–radius power laws keyed off temperature via a (T → mass) lookup.
///   - For giants/supergiants the radius follows from luminosity and
///     temperature via the Stefan–Boltzmann law, L = 4πR²σT⁴, i.e.
///     R/R☉ = sqrt(L/L☉) · (T☉/T)². Mass is a coarse class-based estimate.
///   - White dwarfs get fixed ~Earth-radius / ~0.6 M☉ values.
///
/// Sanity checks (see comments): a G2V (Sun-like) derives T≈5772K, R≈1, M≈1;
/// an A1V (Sirius-like) derives T≈9700K, R≈1.7, M≈2.1; an M2Iab (Betelgeuse)
/// with L≈126000 derives R in the high hundreds of R☉.
struct StellarDerivation {
    let temperatureK: Double
    let radiusSolar: Double
    let massSolar: Double
    /// Estimated luminosity in L☉, used only when the catalog omits it.
    let luminosity: Double

    private static let sunTempK = 5772.0

    init(spectralClass: String, luminosity catalogLum: Double?) {
        let type = SpectralType(parsing: spectralClass)
        let t = type.estimatedTemperatureK
        self.temperatureK = t

        if type.isWhiteDwarf {
            self.radiusSolar = 0.013        // ~Earth-sized
            self.massSolar = 0.6
            self.luminosity = catalogLum ?? StellarDerivation.luminosityFrom(radius: 0.013, tempK: t)
            return
        }

        // Main-sequence mass from temperature (interpolated table, M☉).
        let msMass = StellarDerivation.mainSequenceMass(forTempK: t)

        if type.isSupergiant || type.isGiant {
            // Radius from luminosity + temperature (Stefan–Boltzmann).
            let lum = catalogLum ?? StellarDerivation.giantLuminosity(for: type)
            let r = sqrt(lum) * pow(StellarDerivation.sunTempK / t, 2)
            self.radiusSolar = r
            // Coarse evolved-star mass: giants ~1.5–3 M☉, supergiants ~10–25 M☉.
            self.massSolar = type.isSupergiant ? max(8, msMass) : max(1.5, min(msMass, 4))
            self.luminosity = lum
            return
        }

        // Main sequence (and default for unspecified luminosity class).
        // Mass–luminosity relation: L ≈ M^3.5 for M in ~0.4–2 M☉ range,
        // steeper/shallower outside but 3.5 is a good general exponent.
        self.massSolar = msMass
        let lum = catalogLum ?? pow(msMass, 3.5)
        self.luminosity = lum
        // Mass–radius relation for the main sequence: R ≈ M^0.8 (M ≲ 1),
        // R ≈ M^0.57 (M ≳ 1). Use radius from L+T which is self-consistent.
        self.radiusSolar = sqrt(lum) * pow(StellarDerivation.sunTempK / t, 2)
    }

    /// L/L☉ from radius and temperature (Stefan–Boltzmann).
    private static func luminosityFrom(radius r: Double, tempK t: Double) -> Double {
        pow(r, 2) * pow(t / sunTempK, 4)
    }

    /// Main-sequence mass (M☉) interpolated against effective temperature.
    /// Anchored to standard O–M dwarf values.
    private static func mainSequenceMass(forTempK t: Double) -> Double {
        // (tempK, mass M☉) anchors, hot → cool.
        let anchors: [(t: Double, m: Double)] = [
            (42000, 60), (30000, 18), (20000, 6.5), (15000, 5.4),
            (10000, 2.6), (9000, 2.1), (7500, 1.6), (6800, 1.3),
            (6000, 1.05), (5772, 1.0), (5200, 0.8), (4400, 0.7),
            (3800, 0.5), (3200, 0.3), (2600, 0.12)
        ]
        if t >= anchors.first!.t { return anchors.first!.m }
        if t <= anchors.last!.t { return anchors.last!.m }
        for i in 0..<(anchors.count - 1) {
            let hi = anchors[i], lo = anchors[i + 1]
            if t <= hi.t && t >= lo.t {
                let frac = (t - lo.t) / (hi.t - lo.t)
                return lo.m + frac * (hi.m - lo.m)
            }
        }
        return 1.0
    }

    /// Typical luminosity (L☉) for a giant/supergiant when the catalog omits it.
    private static func giantLuminosity(for type: SpectralType) -> Double {
        if type.isSupergiant { return 50_000 }
        if type.luminosityClass == .ii { return 5_000 }
        return 100  // bright giant / giant default
    }
}
