import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif

/// Fetches Saturn's current RA/Dec and physical state from the Stellarium Web
/// API, falling back to a hardcoded mid-2026 ephemeris when offline.
///
/// This is intentionally a thin async data source: the hosting view owns the
/// refresh cadence (an initial fetch on appear plus a coarse 10-minute poll), so
/// we never touch the network on the render path. Saturn drifts only ~2 arcmin
/// per day, so even a 10-minute refresh is far more often than the sky needs.
///
/// Networking and decoding failures are swallowed into `SaturnPosition.offlineFallback`
/// rather than thrown, so the overlay always has something correct-ish to draw.
final class SaturnEphemeris: PlanetQuerying {

    /// `GET .../objects/info?name=Saturn&format=json`
    private let endpoint = URL(string:
        "https://api.stellarium-web.org/api/objects/info?name=Saturn&format=json")!

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func saturnPosition() async throws -> SaturnPosition {
        do {
            let (data, response) = try await session.data(from: endpoint)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return .offlineFallback
            }
            let info = try JSONDecoder().decode(StellariumInfo.self, from: data)
            // Decode succeeded but RA/Dec missing → unusable, fall back.
            return info.toSaturnPosition() ?? .offlineFallback
        } catch {
            // Any networking/decoding failure → graceful offline values.
            return .offlineFallback
        }
    }
}

// MARK: - Stellarium Web API wire types

/// The subset of `https://api.stellarium-web.org/api/objects/info` we consume.
/// Every field is optional and defensive: the API occasionally omits some, and a
/// missing field falls back to the offline default rather than failing the whole
/// fetch.
private struct StellariumInfo: Decodable {
    let raJ2000: Double?     // degrees
    let decJ2000: Double?    // degrees
    let distance: Double?    // AU
    let vmag: Double?        // apparent magnitude
    let size: Double?        // angular size, arcminutes

    /// Maps the wire payload into our model. Returns nil only when RA/Dec — the
    /// one thing we can't sensibly default — is absent.
    func toSaturnPosition() -> SaturnPosition? {
        guard let raDeg = raJ2000, let decDeg = decJ2000 else { return nil }
        let fallback = SaturnPosition.offlineFallback
        return SaturnPosition(
            ra: raDeg / 15.0,                                   // degrees → hours
            dec: decDeg,
            distanceAU: distance ?? fallback.distanceAU,
            magnitude: vmag ?? fallback.magnitude,
            // `size` is arcminutes; the model wants arcseconds.
            angularDiameterArcSec: size.map { $0 * 60.0 } ?? fallback.angularDiameterArcSec,
            // Ring tilt isn't in the API response; near-edge-on through 2026, so
            // we use the hardcoded value (computed dynamically later).
            ringTiltDeg: fallback.ringTiltDeg,
            computedAt: .now
        )
    }
}

// MARK: - Preview

#if DEBUG
/// Loads Saturn once and prints the result so the ephemeris can be exercised in
/// isolation. Without network access it shows the offline fallback values.
#Preview("Saturn ephemeris") {
    SaturnEphemerisProbe()
}

private struct SaturnEphemerisProbe: View {
    @State private var saturn: SaturnPosition?

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text("SaturnEphemeris").font(DS.Font.headline)
                .foregroundStyle(DS.Color.textPrimary)
            if let s = saturn {
                Group {
                    Text(String(format: "RA  %.3f h", s.ra))
                    Text(String(format: "Dec %+.3f°", s.dec))
                    Text(String(format: "Distance %.2f AU", s.distanceAU))
                    Text(String(format: "Magnitude %.2f", s.magnitude))
                    Text(String(format: "Angular Ø %.1f\"", s.angularDiameterArcSec))
                    Text(String(format: "Ring tilt %.1f°", s.ringTiltDeg))
                }
                .font(DS.Font.dataValue)
                .foregroundStyle(DS.Color.textSecondary)
            } else {
                Text("Loading…").font(DS.Font.body)
                    .foregroundStyle(DS.Color.textTertiary)
            }
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DS.Color.background)
        .task { saturn = try? await SaturnEphemeris().saturnPosition() }
        .preferredColorScheme(.dark)
    }
}
#endif
