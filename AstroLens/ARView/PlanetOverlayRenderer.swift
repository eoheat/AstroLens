import SwiftUI

/// Draws the planets on top of the camera feed. For now that's Saturn only — a
/// warm ringed disc, always labeled, sized for its ~mag +1 brightness, with a
/// generous invisible hit target for taps. Same shape and contract as
/// `StarOverlayRenderer`: a "dumb" view handed the position, asking the engine
/// where it currently projects on screen, and redrawing as the device moves
/// (the engine is `ObservableObject`, so its published attitude drives the
/// redraw upstream).
struct PlanetOverlayRenderer: View {
    /// Saturn's current position; nil while loading or fully offline.
    let saturn: SaturnPosition?
    /// Engine used purely to project RA/Dec → screen point. Observed so the
    /// overlay recomputes the position as the device moves.
    @ObservedObject var engine: SkyAlignmentEngine
    let size: CGSize
    let onTap: () -> Void

    /// Minimum interactive hit-target size (Apple HIG ≈ 44pt).
    private let hitTarget: CGFloat = 44

    var body: some View {
        ZStack {
            if let saturn, let p = engine.screenPosition(ra: saturn.ra, dec: saturn.dec) {
                // Visual layer: the ringed glyph + label.
                SaturnGlyph(magnitude: saturn.magnitude)
                    .position(p)
                    .allowsHitTesting(false)

                // Interaction layer: invisible, oversized tap target on top.
                Color.clear
                    .contentShape(Circle())
                    .frame(width: hitTarget, height: hitTarget)
                    .position(p)
                    .onTapGesture { onTap() }
            }
        }
        .frame(width: size.width, height: size.height)
        // Avoid expensive implicit animations while panning across the sky.
        .animation(nil, value: saturn?.ra)
    }
}

/// A single ringed planet: soft glow, a cream disc, and an encircling ring drawn
/// in three passes (back half → disc → front half) so it correctly wraps the
/// disc. The visual tilt is kept subtle so it always reads as "ringed planet",
/// even though the real 2026 rings are near edge-on.
private struct SaturnGlyph: View {
    let magnitude: Double

    /// Warm cream-yellow, Saturn's recognizable hue. Kept inline (not a DS
    /// token) because it is specific to this glyph.
    private static let cream = Color(red: 0.96, green: 0.88, blue: 0.65)

    /// Subtle visual tilt — reads as a ring regardless of the true near-edge-on
    /// 2026 value.
    private let ringTilt: Angle = .degrees(-12)

    var body: some View {
        let radius = Self.discRadius(forMagnitude: magnitude)
        let disc = radius * 2
        let ringW = disc * 2.4
        let ringH = disc * 0.35

        ZStack {
            // Soft glow halo so a bright planet stands out against the camera.
            Circle()
                .fill(Self.cream.opacity(0.30))
                .frame(width: disc * 2.2, height: disc * 2.2)
                .blur(radius: radius)

            // Ring + disc, drawn back-to-front, then tilted as one unit.
            ZStack {
                ringHalf(width: ringW, height: ringH, front: false)   // far side, behind
                Circle()
                    .fill(Self.cream)
                    .frame(width: disc, height: disc)
                    .shadow(color: Self.cream.opacity(0.9), radius: radius * 0.8)
                ringHalf(width: ringW, height: ringH, front: true)    // near side, in front
            }
            .rotationEffect(ringTilt)

            // Always labeled, with the same night-legible shadow as StarGlyph.
            Text("Saturn")
                .font(DS.Font.caption.weight(.semibold))
                .foregroundStyle(DS.Color.textPrimary)
                .shadow(color: .black.opacity(0.9), radius: 2, x: 0, y: 0)
                .shadow(color: .black.opacity(0.7), radius: 4, x: 0, y: 1)
                .fixedSize()
                .offset(y: -(radius * 2 + 14))
        }
    }

    /// One half of the ring ellipse. `front: true` is the near half that passes
    /// in front of the disc (lower arc); `false` is the far half behind it
    /// (upper arc). We stroke the full ellipse and mask it to the wanted half in
    /// the ring's un-rotated local space.
    private func ringHalf(width: CGFloat, height: CGFloat, front: Bool) -> some View {
        Ellipse()
            .stroke(Self.cream.opacity(0.8), lineWidth: 2)
            .frame(width: width, height: height)
            .mask(
                Rectangle()
                    .frame(width: width, height: height / 2)
                    .offset(y: front ? height / 4 : -height / 4)
            )
    }

    /// Apparent magnitude → disc radius. Saturn is bright (~mag +1), so it draws
    /// larger than most stars; we ease it a touch for dimmer apparitions and
    /// clamp to a sane range.
    static func discRadius(forMagnitude m: Double) -> CGFloat {
        // mag 0 → ~9pt, mag +1 → ~8pt, mag +1.2 → ~7.8pt.
        let r = 9.0 - m
        return CGFloat(max(6.0, min(10.0, r)))
    }
}

#Preview {
    // Render the glyph at a few fixed points (no engine / network needed) to
    // verify the ringed disc and label read correctly.
    ZStack {
        DS.Color.background.ignoresSafeArea()
        GeometryReader { geo in
            ForEach(Array([1.0, 0.4, 1.2].enumerated()), id: \.offset) { idx, mag in
                SaturnGlyphPreviewWrapper(magnitude: mag)
                    .position(x: geo.size.width * 0.5,
                              y: 120 + CGFloat(idx) * 140)
            }
        }
    }
    .preferredColorScheme(.dark)
}

/// Tiny preview helper exposing the private glyph.
private struct SaturnGlyphPreviewWrapper: View {
    let magnitude: Double
    var body: some View { SaturnGlyph(magnitude: magnitude) }
}
