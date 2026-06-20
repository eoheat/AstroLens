import Foundation

/// The core data model every module reads.
///
/// One row from the HYG catalog, normalized. Fields the catalog omits
/// (temperature / radius / mass) are derived from the spectral class by the
/// data pipeline so downstream modules can rely on them being present for
/// main-sequence-ish stars.
struct Star: Identifiable, Codable, Hashable {
    let id: Int                 // HYG catalog ID
    let name: String?           // common name (nil for most)
    let bayer: String?          // e.g. "α Ori"
    let constellation: String?
    let ra: Double              // right ascension (hours, 0..24)
    let dec: Double             // declination (degrees, -90..90)
    let magnitude: Double       // apparent
    let absMagnitude: Double
    let spectralClass: String   // e.g. "M2Iab"
    let distanceLy: Double
    let luminosity: Double?     // in L☉
    let temperatureK: Double?   // derived from spectral class if absent
    let radiusSolar: Double?
    let massSolar: Double?

    init(
        id: Int,
        name: String? = nil,
        bayer: String? = nil,
        constellation: String? = nil,
        ra: Double,
        dec: Double,
        magnitude: Double,
        absMagnitude: Double,
        spectralClass: String,
        distanceLy: Double,
        luminosity: Double? = nil,
        temperatureK: Double? = nil,
        radiusSolar: Double? = nil,
        massSolar: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.bayer = bayer
        self.constellation = constellation
        self.ra = ra
        self.dec = dec
        self.magnitude = magnitude
        self.absMagnitude = absMagnitude
        self.spectralClass = spectralClass
        self.distanceLy = distanceLy
        self.luminosity = luminosity
        self.temperatureK = temperatureK
        self.radiusSolar = radiusSolar
        self.massSolar = massSolar
    }
}

extension Star {
    /// Best display title: common name, else Bayer, else catalog id.
    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let bayer, !bayer.isEmpty { return bayer }
        return "HYG \(id)"
    }

    /// "Betelgeuse / α Orionis" style subtitle when both are present.
    var subtitle: String? {
        switch (name, bayer) {
        case let (n?, b?) where !n.isEmpty && !b.isEmpty: return b
        default: return nil
        }
    }

    var distanceParsecs: Double { distanceLy / 3.26156 }

    /// Parsed spectral type (class, subclass, luminosity class). See SpectralType.
    var parsedSpectralType: SpectralType { SpectralType(parsing: spectralClass) }

    /// Effective temperature, using the catalog value when present and falling
    /// back to a spectral-class estimate otherwise.
    var effectiveTemperatureK: Double {
        temperatureK ?? parsedSpectralType.estimatedTemperatureK
    }
}

// MARK: - Fixtures (shared across previews, mocks, and tests)

extension Star {
    static let betelgeuse = Star(
        id: 27989, name: "Betelgeuse", bayer: "α Ori", constellation: "Orion",
        ra: 5.9195, dec: 7.4071, magnitude: 0.42, absMagnitude: -5.85,
        spectralClass: "M2Iab", distanceLy: 548, luminosity: 126_000,
        temperatureK: 3500, radiusSolar: 887, massSolar: 16.5)

    static let sirius = Star(
        id: 32349, name: "Sirius", bayer: "α CMa", constellation: "Canis Major",
        ra: 6.7525, dec: -16.7161, magnitude: -1.46, absMagnitude: 1.42,
        spectralClass: "A1V", distanceLy: 8.6, luminosity: 25.4,
        temperatureK: 9940, radiusSolar: 1.71, massSolar: 2.06)

    static let sun = Star(
        id: 0, name: "Sun", bayer: nil, constellation: nil,
        ra: 0, dec: 0, magnitude: -26.74, absMagnitude: 4.83,
        spectralClass: "G2V", distanceLy: 0.0000158, luminosity: 1.0,
        temperatureK: 5772, radiusSolar: 1.0, massSolar: 1.0)

    static let rigel = Star(
        id: 24378, name: "Rigel", bayer: "β Ori", constellation: "Orion",
        ra: 5.2423, dec: -8.2016, magnitude: 0.18, absMagnitude: -6.69,
        spectralClass: "B8Ia", distanceLy: 863, luminosity: 120_000,
        temperatureK: 12100, radiusSolar: 78.9, massSolar: 21)

    static let fixtures: [Star] = [betelgeuse, sirius, sun, rigel]
}
