import Foundation
import CoreGraphics

/// Sky alignment → screen mapping. The AR/Alignment team owns the
/// implementation; every other module consumes its output.
protocol SkyAlignmentProvider: AnyObject {
    /// Where the device is currently pointed, in equatorial coords.
    var currentPointing: (ra: Double, dec: Double) { get }

    /// Screen position (points, in the AR view's coordinate space) for a star,
    /// or nil if it is currently off-screen / below the horizon.
    func screenPosition(for star: Star) -> CGPoint?

    /// Stars currently within the field of view.
    func starsInView() -> [Star]
}

/// Star catalog access. The data-pipeline team owns the implementation.
protocol StarQuerying {
    func star(id: Int) -> Star?

    /// All stars within `radiusDeg` of the given equatorial point. Must handle
    /// the RA = 0/24h wraparound correctly.
    func starsInCone(ra: Double, dec: Double, radiusDeg: Double) -> [Star]
}

/// Planet ephemeris access. Mirrors `StarQuerying`: the data layer owns the
/// implementation (currently Saturn only, via the Stellarium Web API), while the
/// AR overlay and detail sheet consume its output. Async because the position is
/// fetched off-device; callers poll it coarsely, never per frame.
protocol PlanetQuerying {
    /// Saturn's current sky position and physical state. Implementations should
    /// degrade gracefully (offline fallback) rather than leave the sky empty.
    func saturnPosition() async throws -> SaturnPosition
}

/// Observation journal logging. The journal team owns the implementation.
protocol ObservationLogging {
    /// Log a star into the current session (creating one if needed).
    func log(_ star: Star, note: String?)

    /// All recorded sessions, most recent first.
    func sessions() -> [ObservationSession]
}

extension ObservationLogging {
    func log(_ star: Star) { log(star, note: nil) }
}
