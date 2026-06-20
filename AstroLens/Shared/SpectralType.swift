import Foundation

/// Harvard spectral class (O B A F G K M) plus the white-dwarf / Wolf-Rayet
/// edge cases the HYG catalog contains. Parsing is deliberately forgiving —
/// the catalog is full of strings like "M2Iab", "G2V", "DA", "kA5hF0mF2",
/// "sdB", "WC8". We extract what we can and never crash.
struct SpectralType: Equatable {

    enum HarvardClass: String, CaseIterable {
        case O, B, A, F, G, K, M
        case whiteDwarf = "D"   // degenerate (white dwarfs: DA, DB, ...)
        case wolfRayet = "W"    // Wolf-Rayet (WN, WC)
        case carbon = "C"       // carbon stars
        case sClass = "S"       // S-type
        case unknown = "?"
    }

    enum LuminosityClass: String {
        case ia0 = "Ia0"        // hypergiant
        case ia = "Ia"          // luminous supergiant
        case ib = "Ib"          // less luminous supergiant
        case ii = "II"          // bright giant
        case iii = "III"        // giant
        case iv = "IV"          // subgiant
        case v = "V"            // main sequence / dwarf
        case vi = "VI"          // subdwarf
        case vii = "VII"        // white dwarf
        case unknown = ""
    }

    let harvardClass: HarvardClass
    /// 0.0 ... 9.9 within the class (e.g. the "2" in "M2"). nil if unspecified.
    let subclass: Double?
    let luminosityClass: LuminosityClass
    /// The original, untouched catalog string.
    let raw: String

    init(parsing raw: String) {
        self.raw = raw
        let trimmed = raw.trimmingCharacters(in: .whitespaces)

        // Find the first Harvard class letter, skipping prefixes like "sd", "k", "g".
        var hClass: HarvardClass = .unknown
        var classIndex: String.Index?
        for idx in trimmed.indices {
            let ch = String(trimmed[idx]).uppercased()
            if let match = HarvardClass(rawValue: ch), match != .unknown {
                hClass = match
                classIndex = idx
                break
            }
        }
        self.harvardClass = hClass

        // Subclass: the numeric digits immediately following the class letter.
        var sub: Double?
        if let classIndex, let after = trimmed.index(classIndex, offsetBy: 1, limitedBy: trimmed.endIndex) {
            var digits = ""
            var i = after
            while i < trimmed.endIndex, trimmed[i].isNumber || trimmed[i] == "." {
                digits.append(trimmed[i])
                i = trimmed.index(after: i)
            }
            sub = Double(digits)
        }
        self.subclass = sub

        // Luminosity class: longest matching roman-numeral token.
        let upper = trimmed.uppercased()
        let order: [LuminosityClass] = [.ia0, .ia, .ib, .iii, .iv, .vii, .vi, .ii, .v]
        var lum: LuminosityClass = .unknown
        for candidate in order where !candidate.rawValue.isEmpty {
            if upper.contains(candidate.rawValue.uppercased()) {
                lum = candidate
                break
            }
        }
        self.luminosityClass = lum
    }

    /// Rough effective temperature (K) from class + subclass. Interpolates
    /// linearly across each class's range. Used only when the catalog lacks a
    /// temperature; not meant to be precise.
    var estimatedTemperatureK: Double {
        // (hot edge at subclass 0, cool edge at subclass 10)
        let range: (hot: Double, cool: Double)
        switch harvardClass {
        case .O:         range = (50_000, 28_000)
        case .B:         range = (28_000, 10_000)
        case .A:         range = (10_000, 7_500)
        case .F:         range = (7_500, 6_000)
        case .G:         range = (6_000, 5_200)
        case .K:         range = (5_200, 3_700)
        case .M:         range = (3_700, 2_400)
        case .whiteDwarf: return 15_000
        case .wolfRayet:  return 50_000
        case .carbon:     return 3_000
        case .sClass:     return 3_200
        case .unknown:    return 5_772
        }
        let t = (subclass ?? 5) / 10.0
        return range.hot + (range.cool - range.hot) * t
    }

    var isMainSequence: Bool { luminosityClass == .v || luminosityClass == .vi }
    var isGiant: Bool { [.iii, .ii].contains(luminosityClass) }
    var isSupergiant: Bool { [.ia0, .ia, .ib].contains(luminosityClass) }
    var isWhiteDwarf: Bool { harvardClass == .whiteDwarf || luminosityClass == .vii }

    /// "M2 Iab" style compact label.
    var label: String {
        var s = harvardClass.rawValue
        if let subclass { s += subclass == subclass.rounded() ? String(Int(subclass)) : String(subclass) }
        if luminosityClass != .unknown { s += " " + luminosityClass.rawValue }
        return s
    }
}
