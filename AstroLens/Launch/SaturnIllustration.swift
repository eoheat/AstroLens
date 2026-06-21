import SwiftUI

/// A fully procedural illustration of Saturn — disc, banded atmosphere, limb
/// darkening, and the tilted ring system — drawn entirely inside a single
/// `Canvas`. No image assets.
///
/// Drawing order follows the painter's algorithm (there is no z-buffer):
///   1. Ring glow — a single wide blurred copy of Ring B behind everything.
///   2. Back rings — the FAR arc only (y < 0 in ring-local space), inverse-
///      clipped to the disc so it never bleeds across the globe.
///   3. The planet disc (covers the back half of the rings).
///   4. The ring shadow cast on the disc, then the front rings (NEAR arc only).
///
/// The rings live in a rotated coordinate space (≈22° tilt). We isolate that
/// transform on a *copy* of the `GraphicsContext` so it never leaks into the
/// disc drawing. The far and near arcs are clipped to disjoint half-planes, so
/// no part of a translucent ring is ever composited twice.
struct SaturnIllustration: View {

    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height * 0.52)

            drawRingGlow(ctx: &ctx, center: center)
            drawBackRings(ctx: &ctx, center: center)
            drawDisc(ctx: &ctx, center: center)
            drawRingShadow(ctx: &ctx, center: center)
            drawFrontRings(ctx: &ctx, center: center)
        }
    }

    // MARK: - Disc geometry

    private let discWidth: CGFloat = 240
    private let discHeight: CGFloat = 220

    /// The disc's bounding rectangle, centered on Saturn's center.
    private func discRect(center: CGPoint) -> CGRect {
        CGRect(
            x: center.x - discWidth / 2,
            y: center.y - discHeight / 2,
            width: discWidth,
            height: discHeight
        )
    }

    private func discPath(center: CGPoint) -> Path {
        Path(ellipseIn: discRect(center: center))
    }

    // MARK: - Disc

    private func drawDisc(ctx: inout GraphicsContext, center: CGPoint) {
        let rect = discRect(center: center)
        let disc = Path(ellipseIn: rect)

        // Base sphere: radial gradient lit from the upper-left.
        let lit = CGPoint(x: rect.minX + rect.width * 0.40,
                          y: rect.minY + rect.height * 0.35)
        let baseShading = GraphicsContext.Shading.radialGradient(
            Gradient(stops: [
                .init(color: Color(hex: 0xE8C878), location: 0.0),
                .init(color: Color(hex: 0xC8943A), location: 0.55),
                .init(color: Color(hex: 0x4A2A10), location: 1.0)
            ]),
            center: lit,
            startRadius: 0,
            endRadius: max(rect.width, rect.height) * 0.62
        )
        ctx.fill(disc, with: baseShading)

        // Cloud bands — thin horizontal ellipses clipped to the disc shape.
        // Each band is described as (vertical offset from center, half-height,
        // color, opacity).
        let bands: [(dy: CGFloat, halfHeight: CGFloat, color: UInt32, alpha: Double)] = [
            (   2, 18 / 2, 0xD4A030, 0.30), // Band1 — near equator
            ( -14, 12 / 2, 0x8A5A20, 0.25), // Band2 — slightly above equator
            (  28, 10 / 2, 0xC09030, 0.20), // Band3 — below equator
            ( -62,  8 / 2, 0x6A4018, 0.35), // Band4 — north pole region
            (  48, 14 / 2, 0xB87820, 0.15), // Band5
            (  78,  6 / 2, 0x503010, 0.40)  // Band6 — darkest, near south limb
        ]
        var bandCtx = ctx
        bandCtx.clip(to: disc)
        for band in bands {
            let bandRect = CGRect(
                x: rect.minX - 8,
                y: center.y + band.dy - band.halfHeight,
                width: rect.width + 16,
                height: band.halfHeight * 2
            )
            bandCtx.fill(
                Path(ellipseIn: bandRect),
                with: .color(Color(hex: band.color, alpha: band.alpha))
            )
        }

        // Limb darkening — radial gradient overlay from clear center to near-black
        // edge. This is what reads the flat disc as a sphere. The disc is an
        // ellipse (240 × 220), so a plain circular gradient would over-darken the
        // top/bottom limb and under-reach the left/right limb. We draw it in a
        // disc-LOCAL space (translate to center, scale by the disc's half-extents)
        // and fill a UNIT circle there; the scale stretches the radial gradient
        // into an ellipse that lands exactly on the limb on all four sides.
        let rx = rect.width / 2
        let ry = rect.height / 2
        var limbCtx = ctx
        limbCtx.translateBy(x: center.x, y: center.y)
        limbCtx.scaleBy(x: rx, y: ry)
        let unitCircle = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2))
        let limbShading = GraphicsContext.Shading.radialGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.55),
                .init(color: Color(hex: 0x000000, alpha: 0.85), location: 1.0)
            ]),
            center: .zero,
            startRadius: 0,
            endRadius: 1
        )
        limbCtx.fill(unitCircle, with: limbShading)

        // Specular highlight — a soft, blurred warm ellipse in the upper-left,
        // scoped to a layer so the blur stays contained.
        ctx.drawLayer { layer in
            layer.clip(to: disc)
            layer.addFilter(.blur(radius: 8))
            let specRect = CGRect(
                x: rect.minX + rect.width * 0.22,
                y: rect.minY + rect.height * 0.20,
                width: 60,
                height: 30
            )
            layer.fill(
                Path(ellipseIn: specRect),
                with: .color(Color(hex: 0xFFF8E0, alpha: 0.20))
            )
        }
    }

    // MARK: - Rings

    private let ringTilt = Angle(radians: -0.38) // ≈ -22°
    private let ringRatio: CGFloat = 5.5         // width : height of the ring plane

    /// One ring band, modeled as a filled annulus between two concentric
    /// ellipses (widths are fractions of the disc width). Bands abut so the
    /// system reads as one continuous ring plane, with the Cassini division a
    /// true dark gap between the bright B and A bands rather than a thin floating
    /// line.
    private struct Ring {
        let innerFactor: CGFloat
        let outerFactor: CGFloat
        let color: UInt32
        let alpha: Double
    }

    private var rings: [Ring] {
        [
            Ring(innerFactor: 1.30, outerFactor: 1.55, color: 0x806040, alpha: 0.45), // D — innermost, faint
            Ring(innerFactor: 1.55, outerFactor: 1.92, color: 0xA08050, alpha: 0.60), // C
            Ring(innerFactor: 1.92, outerFactor: 2.34, color: 0xE0C880, alpha: 0.90), // B — brightest, dominant
            Ring(innerFactor: 2.34, outerFactor: 2.46, color: 0x02010A, alpha: 0.85), // Cassini division (dark gap)
            Ring(innerFactor: 2.46, outerFactor: 2.62, color: 0xC0A060, alpha: 0.78)  // A
        ]
    }

    /// The centered ellipse rect (ring-local space) for a given width factor.
    private func ringRect(factor: CGFloat) -> CGRect {
        let w = discWidth * factor
        let h = w / ringRatio
        return CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
    }

    /// A filled-annulus path (outer ellipse minus inner ellipse) for one ring,
    /// in ring-local space. Filled with the even-odd rule so the hole is cut out.
    private func annulusPath(_ ring: Ring) -> Path {
        var p = Path()
        p.addEllipse(in: ringRect(factor: ring.outerFactor))
        p.addEllipse(in: ringRect(factor: ring.innerFactor))
        return p
    }

    /// Which half of the tilted ring ellipse to paint, in ring-local space.
    /// `far` = the upper arc (y < 0), drawn behind the disc; `near` = the lower
    /// arc (y > 0), drawn in front. Splitting the passes this way keeps them
    /// disjoint so the translucent strokes are never double-composited.
    private enum RingHalf { case far, near }

    /// A large rectangle covering one half-plane in ring-local space, used to
    /// clip a ring pass to either the far (upper) or near (lower) arc.
    private func halfPlanePath(_ half: RingHalf) -> Path {
        let widest = discWidth * 2.6
        switch half {
        case .far:  return Path(CGRect(x: -widest, y: -widest, width: widest * 2, height: widest))
        case .near: return Path(CGRect(x: -widest, y: 0,       width: widest * 2, height: widest))
        }
    }

    /// Draws the ring bands (no glow) for one half of the ellipse in the tilted
    /// ring space. The caller is responsible for any disc clipping.
    private func drawRings(ctx: inout GraphicsContext, center: CGPoint, half: RingHalf) {
        var ringCtx = ctx
        ringCtx.translateBy(x: center.x, y: center.y)
        ringCtx.rotate(by: ringTilt)
        ringCtx.clip(to: halfPlanePath(half))

        for ring in rings {
            ringCtx.fill(
                annulusPath(ring),
                with: .color(Color(hex: ring.color, alpha: ring.alpha)),
                style: FillStyle(eoFill: true)
            )
        }
    }

    /// A single wide, blurred copy of Ring B drawn once behind everything so the
    /// ring system reads as backlit. Inverse-clipped to the disc so the halo does
    /// not wash over the globe; drawn in its own layer so the blur stays contained.
    private func drawRingGlow(ctx: inout GraphicsContext, center: CGPoint) {
        var glowCtx = ctx
        glowCtx.clip(to: discPath(center: center), options: .inverse)
        glowCtx.translateBy(x: center.x, y: center.y)
        glowCtx.rotate(by: ringTilt)
        glowCtx.drawLayer { glow in
            glow.addFilter(.blur(radius: 10))
            // Wide soft stroke along the bright B band's mid-line so the ring
            // system reads as backlit.
            glow.stroke(
                Path(ellipseIn: ringRect(factor: 2.13)),
                with: .color(Color(hex: 0xC09040, alpha: 0.14)),
                style: StrokeStyle(lineWidth: 44)
            )
        }
    }

    private func drawBackRings(ctx: inout GraphicsContext, center: CGPoint) {
        // Far arc only, inverse-clipped to the disc so the back half never bleeds
        // across the globe through the rings' translucent strokes. The opaque disc
        // (drawn next) covers the remainder of the back half via painter's order.
        var backCtx = ctx
        backCtx.clip(to: discPath(center: center), options: .inverse)
        drawRings(ctx: &backCtx, center: center, half: .far)
    }

    private func drawFrontRings(ctx: inout GraphicsContext, center: CGPoint) {
        // Near arc only, painted over the disc. Disjoint from the back pass, so no
        // part of the ring is composited twice.
        drawRings(ctx: &ctx, center: center, half: .near)
    }

    /// A subtle shadow the rings cast across the disc: a thin, blurred dark
    /// ellipse just above the disc center, clipped to the disc.
    private func drawRingShadow(ctx: inout GraphicsContext, center: CGPoint) {
        let rect = discRect(center: center)
        ctx.drawLayer { layer in
            layer.clip(to: discPath(center: center))
            layer.addFilter(.blur(radius: 4))
            let shadowRect = CGRect(
                x: rect.minX,
                y: center.y - 15 - (discHeight * 0.15) / 2,
                width: discWidth,
                height: discHeight * 0.15
            )
            layer.fill(
                Path(ellipseIn: shadowRect),
                with: .color(Color(hex: 0x000000, alpha: 0.40))
            )
        }
    }
}

#Preview {
    SaturnIllustration()
        .frame(width: 360, height: 360)
        .background(Color(hex: 0x02010A))
}
