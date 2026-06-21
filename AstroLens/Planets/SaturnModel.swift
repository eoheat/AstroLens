import Foundation

/// Saturn's current sky position and physical state.
///
/// The first planet the AR overlay supports. Everything here generalizes to the
/// other planets later — only the ephemeris source and a few physical constants
/// are Saturn-specific.
struct SaturnPosition: Equatable {
    let ra: Double                     // hours, J2000 equatorial
    let dec: Double                    // degrees
    let distanceAU: Double             // Earth–Saturn distance
    let magnitude: Double              // apparent magnitude (typically +0.5 to +1.2)
    let angularDiameterArcSec: Double  // rings+disc, typically 15–20"
    let ringTiltDeg: Double            // B: positive = north pole tilted toward Earth
    let computedAt: Date
}

extension SaturnPosition {
    /// Hardcoded mid-2026 ephemeris. Used when the Stellarium API is unreachable
    /// and by previews / mocks so the AR view always has a plausible Saturn to
    /// draw. Saturn sits in Aquarius (~RA 22.1h, Dec −12.8°) through 2026 with
    /// its rings close to edge-on.
    static var offlineFallback: SaturnPosition {
        SaturnPosition(ra: 22.1, dec: -12.8, distanceAU: 9.5,
                       magnitude: 1.0, angularDiameterArcSec: 17.5,
                       ringTiltDeg: 3.7, computedAt: .now)
    }
}
