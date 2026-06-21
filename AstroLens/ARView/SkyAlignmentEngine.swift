import Foundation
import CoreGraphics
import CoreMotion
import CoreLocation
import simd

/// Fuses device attitude (CoreMotion), location + true heading (CoreLocation),
/// and Local Sidereal Time to map where the device is pointed onto the
/// equatorial (RA/Dec) sphere, and to project catalog stars back onto the
/// screen for the AR overlay.
///
/// ## Coordinate pipeline
/// 1. CoreMotion gives device attitude in the `.xTrueNorthZVertical` reference
///    frame. In that frame the world axes are: +X → True North, +Y → West,
///    +Z → up (away from gravity). Crucially Apple references this frame to
///    **true** north (it internally fuses the magnetometer + gyros + the
///    location-derived magnetic declination), so we do NOT need to add the
///    magnetic declination ourselves — see the magnetic-declination note below.
/// 2. We take the device's pointing direction (the camera looks out the back,
///    i.e. along the device's −Z axis) and rotate it into that world frame to
///    obtain an **azimuth/altitude** (horizontal coordinates).
/// 3. Horizontal coords + observer latitude + Local Sidereal Time give us the
///    equatorial RA/Dec the device center is pointed at (`currentPointing`).
/// 4. To draw a star we go the other way: its RA/Dec → alt/az → an angle
///    offset from the device center → a gnomonic projection onto the screen.
///
/// ## Magnetic declination / true north
/// `.xTrueNorthZVertical` is already corrected to geographic (true) north by
/// CoreMotion using the device's location, so attitude-derived azimuth is true
/// azimuth. CLLocationManager's `trueHeading` (vs `magneticHeading`) is likewise
/// true-north referenced. We therefore work entirely in **true** azimuth and
/// never apply a manual declination correction. The only residual error is
/// slow compass drift / hard-iron bias, which the user can null out with
/// `calibrate(knownStar:tappedAt:)` (stored as `headingOffsetRad`).
final class SkyAlignmentEngine: NSObject, ObservableObject, SkyAlignmentProvider {

    // MARK: Tunables

    /// Horizontal field of view used for the gnomonic projection. ~60° is a
    /// reasonable approximation of a phone's rear camera in portrait-ish use;
    /// the integrator can tune this against the actual AR camera intrinsics.
    var horizontalFOVDegrees: Double = 60

    /// Cone radius used when asking the catalog which stars might be on screen.
    /// A little larger than half the diagonal FOV so stars near the edge aren't
    /// culled prematurely.
    var queryConeRadiusDegrees: Double = 45

    /// Exponential smoothing factor for attitude (0 = frozen, 1 = no smoothing).
    /// Small values reduce jitter at the cost of a little lag.
    var smoothing: Double = 0.15

    // MARK: Injected dependencies

    /// Catalog used by `starsInView()`. Set by the hosting view on appear.
    var starQuery: StarQuerying?

    /// The view's pixel/point size, set by the SwiftUI layer. Drives projection.
    var screenSize: CGSize = .zero

    // MARK: Published state (drives the SwiftUI overlay redraw)

    /// Smoothed pointing direction in the true-north world frame, as a unit
    /// vector. Published so the overlay recomputes when the device moves.
    @Published private(set) var pointingVector: simd_double3 = .init(1, 0, 0)

    /// Current observer location. nil until the first fix.
    @Published private(set) var location: CLLocation?

    /// Whether we currently have a usable attitude + location fix.
    @Published private(set) var isTracking = false

    @Published private(set) var lastError: String?

    // MARK: Private

    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private let locationManager = CLLocationManager()

    /// Calibration offset applied to azimuth (radians). Computed by `calibrate`.
    private var headingOffsetRad: Double = 0

    /// Smoothed device→world rotation. We smooth the *vector* outputs rather
    /// than quaternions to keep the math simple and stable.
    private var smoothedPointing: simd_double3?
    private var smoothedUp: simd_double3 = .init(0, 0, 1)

    // MARK: Lifecycle

    override init() {
        motionQueue.name = "com.astrolens.skyalignment.motion"
        motionQueue.maxConcurrentOperationCount = 1
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        locationManager.headingFilter = 1 // degrees
    }

    /// Request permissions and begin motion + location updates.
    func start() {
        // Location: when-in-use is enough for sky alignment.
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            locationManager.startUpdatingHeading()
        }

        guard motion.isDeviceMotionAvailable else {
            lastError = "Device motion unavailable (running in Simulator?)."
            return
        }

        // `.xTrueNorthZVertical`: world +X = true north, +Z = up. This is the
        // reference frame that gives us true-north-referenced attitude.
        motion.deviceMotionUpdateInterval = 1.0 / 60.0
        motion.startDeviceMotionUpdates(
            using: .xTrueNorthZVertical,
            to: motionQueue
        ) { [weak self] dm, _ in
            guard let self, let dm else { return }
            self.ingest(deviceMotion: dm)
        }
    }

    /// Stop all sensor updates (call when the AR view disappears).
    func stop() {
        motion.stopDeviceMotionUpdates()
        locationManager.stopUpdatingLocation()
        locationManager.stopUpdatingHeading()
        isTracking = false
    }

    // MARK: Attitude ingestion

    private func ingest(deviceMotion dm: CMDeviceMotion) {
        // Apple's attitude rotation matrix maps a vector expressed in the
        // *device* frame into the *reference* (world) frame. The phone's rear
        // camera points out the back of the device, which is the device's −Z
        // axis. The screen "up" direction is the device's +Y axis.
        let r = dm.attitude.rotationMatrix
        let m = simd_double3x3(rows: [
            simd_double3(r.m11, r.m12, r.m13),
            simd_double3(r.m21, r.m22, r.m23),
            simd_double3(r.m31, r.m32, r.m33)
        ])

        // Device-frame basis vectors of interest.
        let deviceForward = simd_double3(0, 0, -1) // camera bore (out the back)
        let deviceUp      = simd_double3(0, 1, 0)  // top of the screen

        var worldForward = simd_mul(m, deviceForward)
        var worldUp      = simd_mul(m, deviceUp)
        worldForward = simd_normalize(worldForward)
        worldUp = simd_normalize(worldUp)

        // Exponential smoothing of the world-frame vectors to kill jitter.
        let s = smoothing
        if let prev = smoothedPointing {
            smoothedPointing = simd_normalize(prev * (1 - s) + worldForward * s)
            smoothedUp = simd_normalize(smoothedUp * (1 - s) + worldUp * s)
        } else {
            smoothedPointing = worldForward
            smoothedUp = worldUp
        }

        let p = smoothedPointing ?? worldForward
        DispatchQueue.main.async {
            self.pointingVector = p
            self.isTracking = self.location != nil
        }
    }

    // MARK: SkyAlignmentProvider

    var currentPointing: (ra: Double, dec: Double) {
        let (az, alt) = azAlt(forWorldVector: pointingVector)
        guard let loc = location else {
            // No location yet → we can't convert to RA/Dec. Return the
            // celestial equator at the current LST guess as a harmless default.
            return (ra: localSiderealTimeHours(longitudeDeg: 0), dec: 0)
        }
        let lst = localSiderealTimeHours(longitudeDeg: loc.coordinate.longitude)
        return equatorial(fromAzimuth: az, altitude: alt,
                          latitudeDeg: loc.coordinate.latitude, lstHours: lst)
    }

    func screenPosition(for star: Star) -> CGPoint? {
        screenPosition(ra: star.ra, dec: star.dec)
    }

    /// Projects any equatorial coordinate onto the screen using the exact same
    /// gnomonic projection used for stars. `ra` is in hours, `dec` in degrees
    /// (same units as the star catalog). Returns nil if off-screen or below the
    /// horizon. Used by the planet overlay, which works in raw RA/Dec rather
    /// than `Star`.
    func screenPosition(ra: Double, dec: Double) -> CGPoint? {
        guard screenSize.width > 0, screenSize.height > 0 else { return nil }
        guard let loc = location else { return nil }

        let lat = loc.coordinate.latitude
        let lst = localSiderealTimeHours(longitudeDeg: loc.coordinate.longitude)

        // RA/Dec → alt/az for this observer. `horizontal` normalizes the hour
        // angle internally, so the RA = 0/24h wraparound is handled here too.
        let (az, alt) = horizontal(fromRAHours: ra, decDeg: dec,
                                   latitudeDeg: lat, lstHours: lst)
        // Below the horizon → never visible.
        if alt < 0 { return nil }

        // Build a world-frame unit vector and project it through the same camera
        // basis we derived from device attitude.
        let world = worldVector(azimuthRad: az.degreesToRadians,
                                altitudeRad: alt.degreesToRadians)
        return project(worldVector: world)
    }

    func starsInView() -> [Star] {
        guard let starQuery else { return [] }
        let p = currentPointing
        let candidates = starQuery.starsInCone(ra: p.ra, dec: p.dec,
                                               radiusDeg: queryConeRadiusDegrees)
        // Final cull to what actually projects on-screen.
        return candidates.filter { screenPosition(for: $0) != nil }
    }

    // MARK: Calibration

    /// Manual heading calibration. The user taps a star they can identify; we
    /// compute the azimuth the *device* thought that screen point corresponded
    /// to, compare it to the star's true azimuth, and store the difference as
    /// `headingOffsetRad` so subsequent projections compensate for compass drift.
    func calibrate(knownStar: Star, tappedAt point: CGPoint) {
        guard let loc = location else { return }
        let lat = loc.coordinate.latitude
        let lst = localSiderealTimeHours(longitudeDeg: loc.coordinate.longitude)

        // True azimuth of the star the user identified.
        let (trueAz, _) = horizontal(fromRAHours: knownStar.ra, decDeg: knownStar.dec,
                                     latitudeDeg: lat, lstHours: lst)

        // Azimuth the device currently attributes to the tapped screen point.
        let tappedWorld = unproject(point: point)
        let (deviceAz, _) = azAlt(forWorldVector: tappedWorld)

        // Offset needed so deviceAz + offset == trueAz. Reset first so we solve
        // for the absolute correction, then normalize to (−π, π].
        let raw = (trueAz - deviceAz).degreesToRadians + headingOffsetRad
        headingOffsetRad = atan2(sin(raw), cos(raw))
    }

    func resetCalibration() { headingOffsetRad = 0 }

    // MARK: - Projection helpers

    /// Apply the calibration heading offset to a world vector by rotating it
    /// about the local vertical (Z) axis.
    private func applyHeadingOffset(_ v: simd_double3) -> simd_double3 {
        guard headingOffsetRad != 0 else { return v }
        let c = cos(headingOffsetRad), s = sin(headingOffsetRad)
        // Rotation about +Z (up).
        return simd_double3(
            v.x * c - v.y * s,
            v.x * s + v.y * c,
            v.z
        )
    }

    /// Gnomonic projection of a world-frame unit vector onto the screen using
    /// the camera basis (forward / right / up) derived from device attitude.
    /// Returns nil if the point is behind the camera or outside the FOV.
    private func project(worldVector starWorld: simd_double3) -> CGPoint? {
        let forward = simd_normalize(pointingVector)
        // Right-handed camera basis. `smoothedUp` is the screen-up direction in
        // the world; right = forward × up (note sign for screen handedness).
        var up = smoothedUp
        // Re-orthogonalize up against forward.
        up = simd_normalize(up - forward * simd_dot(up, forward))
        let right = simd_normalize(simd_cross(forward, up))

        // Component of the star along each camera axis.
        let f = simd_dot(starWorld, forward)
        // Behind the viewer.
        if f <= 0.0001 { return nil }

        let x = simd_dot(starWorld, right)
        let y = simd_dot(starWorld, up)

        // Gnomonic: tangent-plane coordinates = component / forward-component.
        let tanX = x / f
        let tanY = y / f

        // Half-FOV in tangent units sets the screen scale.
        let halfFOV = (horizontalFOVDegrees * 0.5).degreesToRadians
        let maxTan = tan(halfFOV)
        // Scale so that ±maxTan maps to ±halfWidth.
        let halfW = Double(screenSize.width) * 0.5
        let scale = halfW / maxTan

        let screenX = halfW + tanX * scale
        // Screen Y grows downward, world up grows upward → invert.
        let screenY = Double(screenSize.height) * 0.5 - tanY * scale

        // Cull anything well outside the view bounds (with a small margin).
        let margin = 40.0
        if screenX < -margin || screenX > Double(screenSize.width) + margin
            || screenY < -margin || screenY > Double(screenSize.height) + margin {
            return nil
        }
        return CGPoint(x: screenX, y: screenY)
    }

    /// Inverse of `project`: a screen point → a world-frame direction. Used by
    /// calibration to find what the device thinks a tapped point points at.
    private func unproject(point: CGPoint) -> simd_double3 {
        let forward = simd_normalize(pointingVector)
        var up = smoothedUp
        up = simd_normalize(up - forward * simd_dot(up, forward))
        let right = simd_normalize(simd_cross(forward, up))

        let halfFOV = (horizontalFOVDegrees * 0.5).degreesToRadians
        let maxTan = tan(halfFOV)
        let halfW = Double(screenSize.width) * 0.5
        let scale = halfW / maxTan

        let tanX = (Double(point.x) - halfW) / scale
        let tanY = (Double(screenSize.height) * 0.5 - Double(point.y)) / scale

        let v = forward + right * tanX + up * tanY
        return simd_normalize(v)
    }

    // MARK: - Spherical / world-vector conversions

    /// World-frame unit vector for a given azimuth (from true north, measured
    /// eastward) and altitude. World axes: +X = true north, +Y = west, +Z = up.
    private func worldVector(azimuthRad az: Double, altitudeRad alt: Double) -> simd_double3 {
        let azAdj = az + headingOffsetRad // apply calibration in azimuth
        // North component (X), West component (Y), Up (Z). Azimuth measured
        // clockwise from north toward east → east is −Y (since +Y is west).
        let cosAlt = cos(alt)
        let x = cosAlt * cos(azAdj)        // north
        let y = -cosAlt * sin(azAdj)       // +Y is west, east is negative
        let z = sin(alt)                   // up
        return simd_double3(x, y, z)
    }

    /// Inverse: world-frame vector → (azimuth°, altitude°). Applies the stored
    /// calibration offset so consumers see corrected azimuth.
    private func azAlt(forWorldVector vRaw: simd_double3) -> (az: Double, alt: Double) {
        let v = applyHeadingOffset(simd_normalize(vRaw))
        let alt = asin(max(-1, min(1, v.z))).radiansToDegrees
        // azimuth from north, clockwise toward east. east = −Y.
        var az = atan2(-v.y, v.x).radiansToDegrees
        if az < 0 { az += 360 }
        return (az, alt)
    }

    // MARK: - Astronomy: time

    /// Local Sidereal Time in hours (0..24) for the current date and a given
    /// east-positive longitude. Uses the Meeus mean-sidereal-time formula.
    func localSiderealTimeHours(longitudeDeg: Double, date: Date = Date()) -> Double {
        // Julian Date from Unix time. Unix epoch = JD 2440587.5.
        let jd = date.timeIntervalSince1970 / 86400.0 + 2440587.5
        let t = (jd - 2451545.0) / 36525.0 // Julian centuries since J2000.0

        // Greenwich Mean Sidereal Time in degrees (Meeus 12.4).
        var gmst = 280.46061837
            + 360.98564736629 * (jd - 2451545.0)
            + 0.000387933 * t * t
            - (t * t * t) / 38710000.0
        gmst = gmst.truncatingRemainder(dividingBy: 360)
        if gmst < 0 { gmst += 360 }

        // Local sidereal time: add east longitude.
        var lstDeg = gmst + longitudeDeg
        lstDeg = lstDeg.truncatingRemainder(dividingBy: 360)
        if lstDeg < 0 { lstDeg += 360 }
        return lstDeg / 15.0 // degrees → hours
    }

    // MARK: - Astronomy: coordinate transforms

    /// Equatorial (RA hours, Dec°) → Horizontal (azimuth°, altitude°).
    /// azimuth measured from true north, clockwise (eastward).
    private func horizontal(fromRAHours ra: Double, decDeg dec: Double,
                            latitudeDeg lat: Double, lstHours lst: Double)
    -> (az: Double, alt: Double) {
        // Hour angle (degrees), normalized to (−180, 180].
        var haDeg = (lst - ra) * 15.0
        haDeg = haDeg.truncatingRemainder(dividingBy: 360)
        if haDeg < -180 { haDeg += 360 }
        if haDeg > 180 { haDeg -= 360 }

        let ha = haDeg.degreesToRadians
        let d = dec.degreesToRadians
        let phi = lat.degreesToRadians

        let sinAlt = sin(d) * sin(phi) + cos(d) * cos(phi) * cos(ha)
        let alt = asin(max(-1, min(1, sinAlt)))

        // Azimuth measured from north, eastward. Standard formula:
        let y = -cos(d) * sin(ha)
        let x = sin(d) * cos(phi) - cos(d) * sin(phi) * cos(ha)
        var az = atan2(y, x).radiansToDegrees
        if az < 0 { az += 360 }

        return (az, alt.radiansToDegrees)
    }

    /// Horizontal (azimuth°, altitude°) → Equatorial (RA hours, Dec°).
    private func equatorial(fromAzimuth az: Double, altitude alt: Double,
                            latitudeDeg lat: Double, lstHours lst: Double)
    -> (ra: Double, dec: Double) {
        let a = az.degreesToRadians
        let h = alt.degreesToRadians
        let phi = lat.degreesToRadians

        let sinDec = sin(h) * sin(phi) + cos(h) * cos(phi) * cos(a)
        let dec = asin(max(-1, min(1, sinDec)))

        let y = -sin(a) * cos(h)
        let x = cos(phi) * sin(h) - sin(phi) * cos(h) * cos(a)
        let ha = atan2(y, x).radiansToDegrees // hour angle in degrees

        // RA = LST − HA. Convert HA degrees → hours, wrap to 0..24.
        var ra = lst - ha / 15.0
        ra = ra.truncatingRemainder(dividingBy: 24)
        if ra < 0 { ra += 24 }

        return (ra, dec.radiansToDegrees)
    }
}

// MARK: - CLLocationManagerDelegate

extension SkyAlignmentEngine: CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        DispatchQueue.main.async {
            self.location = loc
            self.isTracking = self.smoothedPointing != nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { self.lastError = error.localizedDescription }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
        case .denied, .restricted:
            DispatchQueue.main.async {
                self.lastError = "Location permission denied — sky alignment needs your location."
            }
        default:
            break
        }
    }
}

// MARK: - Angle helpers

private extension Double {
    var degreesToRadians: Double { self * .pi / 180 }
    var radiansToDegrees: Double { self * 180 / .pi }
}

private extension simd_double3x3 {
    init(rows: [simd_double3]) {
        // simd matrices are column-major; build columns from the given rows.
        self.init(
            simd_double3(rows[0].x, rows[1].x, rows[2].x),
            simd_double3(rows[0].y, rows[1].y, rows[2].y),
            simd_double3(rows[0].z, rows[1].z, rows[2].z)
        )
    }
}
