import SwiftUI

/// Draws the visible stars on top of the camera feed: a glowing dot per star,
/// sized by apparent magnitude and tinted by spectral class, with night-legible
/// labels for the bright ones and generous invisible hit targets for taps.
///
/// This view is intentionally "dumb": it is handed the already-visible stars
/// and asks the alignment engine for each one's current screen position. The
/// host re-feeds it as the device moves (the engine is an `ObservableObject`,
/// so its `@Published pointingVector` drives the redraw upstream).
struct StarOverlayRenderer: View {
    let stars: [Star]
    /// Engine used purely to project a star → screen point. Observed so the
    /// overlay recomputes positions as the device moves.
    @ObservedObject var engine: SkyAlignmentEngine
    let size: CGSize
    let onTap: (Star) -> Void

    /// Minimum interactive hit-target size (Apple HIG ≈ 44pt).
    private let hitTarget: CGFloat = 44

    var body: some View {
        ZStack {
            // Visual layer: glow dots + labels.
            ForEach(stars) { star in
                if let p = engine.screenPosition(for: star) {
                    StarGlyph(star: star)
                        .position(p)
                        .allowsHitTesting(false)
                }
            }

            // Interaction layer: invisible, oversized tap targets on top so
            // even faint stars are comfortably tappable.
            ForEach(stars) { star in
                if let p = engine.screenPosition(for: star) {
                    Color.clear
                        .contentShape(Circle())
                        .frame(width: hitTarget, height: hitTarget)
                        .position(p)
                        .onTapGesture { onTap(star) }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        // Avoid expensive implicit animations while panning across the sky.
        .animation(nil, value: stars.count)
    }
}

/// A single star: soft glow halo, solid core, and a label when bright.
private struct StarGlyph: View {
    let star: Star

    var body: some View {
        let color = DS.Color.spectral(star.spectralClass)
        let radius = Self.radius(forMagnitude: star.magnitude)

        ZStack {
            // Soft glow halo.
            Circle()
                .fill(color.opacity(0.35))
                .frame(width: radius * 4, height: radius * 4)
                .blur(radius: radius * 1.4)

            // Bright core.
            Circle()
                .fill(color)
                .frame(width: radius * 2, height: radius * 2)
                .shadow(color: color.opacity(0.9), radius: radius * 1.2)

            // Label only for bright stars to keep the sky uncluttered.
            if star.magnitude < 3.0 {
                Text(star.displayName)
                    .font(DS.Font.caption.weight(.semibold))
                    .foregroundStyle(DS.Color.textPrimary)
                    // Dark stroke/shadow for legibility against bright camera.
                    .shadow(color: .black.opacity(0.9), radius: 2, x: 0, y: 0)
                    .shadow(color: .black.opacity(0.7), radius: 4, x: 0, y: 1)
                    .fixedSize()
                    .offset(y: -(radius * 2 + 12))
            }
        }
    }

    /// Apparent magnitude → dot radius. Magnitude is reverse-logarithmic
    /// (brighter = smaller number), so we invert and clamp to a sane range.
    static func radius(forMagnitude m: Double) -> CGFloat {
        // Map mag −1.5 (Sirius) .. 6 (naked-eye limit) → ~5pt .. ~1pt.
        let bright = 6.0
        let r = (bright - m) * 0.9
        return CGFloat(max(1.2, min(5.5, r)))
    }
}

#Preview {
    // Lay out a few fixtures at fixed points using a fake engine that always
    // returns a position so the glyphs render in the preview canvas.
    ZStack {
        DS.Color.background.ignoresSafeArea()
        GeometryReader { geo in
            ForEach(Array(Star.fixtures.enumerated()), id: \.element.id) { idx, star in
                StarGlyphPreviewWrapper(star: star)
                    .position(
                        x: geo.size.width * 0.5,
                        y: 80 + CGFloat(idx) * 110
                    )
            }
        }
    }
    .preferredColorScheme(.dark)
}

/// Tiny preview helper exposing the private glyph.
private struct StarGlyphPreviewWrapper: View {
    let star: Star
    var body: some View { StarGlyph(star: star) }
}
