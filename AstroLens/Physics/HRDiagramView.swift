import SwiftUI

/// Hertzsprung–Russell diagram.
///
/// Correctness notes (these are the things that are easy to get wrong):
///   • X axis = effective temperature, plotted **right-to-left**: hot stars
///     (~30,000 K) sit on the LEFT, cool stars (~2,500 K) on the RIGHT. Log scale.
///   • Y axis = luminosity in L☉, log scale, 10^-4 (bottom) → 10^6 (top).
///   • The main sequence runs from upper-left (hot, luminous) to lower-right
///     (cool, faint). Giants live upper-right, white dwarfs lower-left.
///
/// The tapped star's marker animates (scale + opacity) into place on appear.
struct HRDiagramView: View {

    let star: Star

    // Axis domains.
    private let tempHotK: Double = 30_000   // left edge
    private let tempCoolK: Double = 2_500   // right edge
    private let lumMin: Double = 1e-4        // bottom
    private let lumMax: Double = 1e6         // top

    private let plotInset = EdgeInsets(top: 16, leading: 44, bottom: 28, trailing: 16)

    @State private var appeared = false

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                Text("HERTZSPRUNG–RUSSELL DIAGRAM")
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)

                Canvas { ctx, size in
                    let plot = plotRect(in: size)
                    drawGridAndAxes(ctx: &ctx, plot: plot)
                    drawRegions(ctx: &ctx, plot: plot)
                    drawMainSequence(ctx: &ctx, plot: plot)
                    drawStar(ctx: &ctx, plot: plot)
                }
                .frame(height: 300)
                .background(DS.Color.background, in: RoundedRectangle(cornerRadius: DS.Radius.sm))

                legend
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.15)) {
                appeared = true
            }
        }
    }

    // MARK: - Legend

    private var legend: some View {
        HStack(spacing: DS.Space.md) {
            Circle()
                .fill(DS.Color.spectral(star.spectralClass))
                .frame(width: 10, height: 10)
            Text(star.displayName)
                .font(DS.Font.caption)
                .foregroundStyle(DS.Color.textSecondary)
            Spacer()
            Text(String(format: "%.0f K · %@ L☉", star.effectiveTemperatureK, lumString))
                .font(DS.Font.dataCaption)
                .foregroundStyle(DS.Color.textTertiary)
        }
    }

    private var lumString: String {
        let l = luminosity
        if l >= 1000 { return String(format: "%.0f", l) }
        if l >= 1 { return String(format: "%.1f", l) }
        return String(format: "%.3f", l)
    }

    // MARK: - Derived luminosity

    /// Luminosity in L☉. Falls back to the absolute-magnitude relation
    /// L/L☉ = 10^((M_sun − M_abs)/2.5), with M_sun = +4.83 (bolometric-ish).
    private var luminosity: Double {
        if let l = star.luminosity, l > 0 { return l }
        return pow(10.0, (4.83 - star.absMagnitude) / 2.5)
    }

    // MARK: - Coordinate mapping

    private func plotRect(in size: CGSize) -> CGRect {
        CGRect(
            x: plotInset.leading,
            y: plotInset.top,
            width: size.width - plotInset.leading - plotInset.trailing,
            height: size.height - plotInset.top - plotInset.bottom
        )
    }

    /// Temperature → x. Hot on the LEFT (x small), cool on the RIGHT (x large).
    /// Because the temperature axis is reversed, higher temperature maps to a
    /// smaller fractional position.
    private func xFor(temperature t: Double, in plot: CGRect) -> CGFloat {
        let logT = log10(max(min(t, tempHotK), tempCoolK))
        let logHot = log10(tempHotK)
        let logCool = log10(tempCoolK)
        // frac = 0 at hot edge, 1 at cool edge
        let frac = (logHot - logT) / (logHot - logCool)
        return plot.minX + CGFloat(frac) * plot.width
    }

    /// Luminosity → y. Luminous at TOP (y small), faint at BOTTOM (y large).
    private func yFor(luminosity l: Double, in plot: CGRect) -> CGFloat {
        let logL = log10(max(min(l, lumMax), lumMin))
        let logTop = log10(lumMax)
        let logBot = log10(lumMin)
        let frac = (logTop - logL) / (logTop - logBot)
        return plot.minY + CGFloat(frac) * plot.height
    }

    // MARK: - Drawing

    private func drawGridAndAxes(ctx: inout GraphicsContext, plot: CGRect) {
        // Plot border
        let border = Path(plot)
        ctx.stroke(border, with: .color(DS.Color.hairline), lineWidth: 1)

        // Temperature ticks (K). Listed hot→cool; they appear left→right.
        let tempTicks: [Double] = [30_000, 10_000, 6_000, 4_000, 3_000]
        for t in tempTicks {
            let x = xFor(temperature: t, in: plot)
            var grid = Path()
            grid.move(to: CGPoint(x: x, y: plot.minY))
            grid.addLine(to: CGPoint(x: x, y: plot.maxY))
            ctx.stroke(grid, with: .color(DS.Color.hairline.opacity(0.6)), lineWidth: 0.5)

            let label = t >= 1000 ? "\(Int(t / 1000))k" : "\(Int(t))"
            ctx.draw(
                Text(label).font(DS.Font.dataCaption).foregroundColor(DS.Color.textTertiary),
                at: CGPoint(x: x, y: plot.maxY + 10)
            )
        }

        // Luminosity ticks (powers of ten).
        let lumExponents: [Int] = [6, 4, 2, 0, -2, -4]
        for e in lumExponents {
            let y = yFor(luminosity: pow(10.0, Double(e)), in: plot)
            var grid = Path()
            grid.move(to: CGPoint(x: plot.minX, y: y))
            grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            ctx.stroke(grid, with: .color(DS.Color.hairline.opacity(0.6)), lineWidth: 0.5)

            ctx.draw(
                Text("10\(superscript(e))").font(DS.Font.dataCaption).foregroundColor(DS.Color.textTertiary),
                at: CGPoint(x: plot.minX - 18, y: y)
            )
        }

        // Axis titles
        ctx.draw(
            Text("Temperature (K) →  cooler").font(DS.Font.dataCaption).foregroundColor(DS.Color.textTertiary),
            at: CGPoint(x: plot.midX, y: plot.maxY + 22)
        )
    }

    private func drawRegions(ctx: inout GraphicsContext, plot: CGRect) {
        // Giants: upper-right region (cool + luminous).
        let giants = regionPath(
            corners: [
                (4_800, 1e2), (3_000, 1e2), (3_000, 1e5), (5_000, 1e5)
            ], in: plot)
        ctx.fill(giants, with: .color(DS.Color.danger.opacity(0.06)))
        ctx.draw(
            Text("Giants").font(DS.Font.dataCaption).foregroundColor(DS.Color.textTertiary.opacity(0.8)),
            at: CGPoint(x: xFor(temperature: 3_600, in: plot), y: yFor(luminosity: 1e4, in: plot))
        )

        // White dwarfs: lower-left region (hot + faint).
        let dwarfs = regionPath(
            corners: [
                (30_000, 1e-4), (8_000, 1e-4), (8_000, 1e-1), (30_000, 1e-1)
            ], in: plot)
        ctx.fill(dwarfs, with: .color(DS.Color.accent.opacity(0.06)))
        ctx.draw(
            Text("White dwarfs").font(DS.Font.dataCaption).foregroundColor(DS.Color.textTertiary.opacity(0.8)),
            at: CGPoint(x: xFor(temperature: 14_000, in: plot), y: yFor(luminosity: 3e-3, in: plot))
        )
    }

    private func regionPath(corners: [(Double, Double)], in plot: CGRect) -> Path {
        var p = Path()
        for (i, c) in corners.enumerated() {
            let pt = CGPoint(x: xFor(temperature: c.0, in: plot), y: yFor(luminosity: c.1, in: plot))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    /// The main-sequence band — a diagonal strip of representative (T, L) points
    /// from hot O dwarfs to cool M dwarfs.
    private func drawMainSequence(ctx: inout GraphicsContext, plot: CGRect) {
        // (temperature K, luminosity L☉) along the ZAMS, hot → cool.
        let ms: [(Double, Double)] = [
            (40_000, 1e5),
            (20_000, 1e4),
            (10_000, 25),     // ~A
            (7_500, 5),       // ~F
            (5_772, 1.0),     // Sun
            (4_500, 0.2),     // ~K
            (3_500, 0.02),    // ~M
            (3_000, 3e-3)
        ]
        var line = Path()
        for (i, p) in ms.enumerated() {
            let pt = CGPoint(x: xFor(temperature: p.0, in: plot), y: yFor(luminosity: p.1, in: plot))
            if i == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
        }
        // Band: stroke a wide translucent line, then a thinner brighter one.
        ctx.stroke(line, with: .color(DS.Color.textSecondary.opacity(0.18)),
                   style: StrokeStyle(lineWidth: 22, lineCap: .round, lineJoin: .round))
        ctx.stroke(line, with: .color(DS.Color.textSecondary.opacity(0.5)),
                   style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

        ctx.draw(
            Text("Main sequence").font(DS.Font.dataCaption).foregroundColor(DS.Color.textSecondary.opacity(0.9)),
            at: CGPoint(x: xFor(temperature: 6_200, in: plot), y: yFor(luminosity: 0.05, in: plot))
        )
    }

    private func drawStar(ctx: inout GraphicsContext, plot: CGRect) {
        let color = DS.Color.spectral(star.spectralClass)
        let target = CGPoint(
            x: xFor(temperature: star.effectiveTemperatureK, in: plot),
            y: yFor(luminosity: luminosity, in: plot)
        )
        // Animate: start slightly above target and faint/small, settle in.
        let progress = appeared ? 1.0 : 0.0
        let start = CGPoint(x: target.x, y: target.y - 24)
        let pos = CGPoint(
            x: start.x + (target.x - start.x) * progress,
            y: start.y + (target.y - start.y) * progress
        )
        let radius = 4 + 4 * progress
        let opacity = progress

        // Glow
        let glow = Path(ellipseIn: CGRect(
            x: pos.x - radius * 2.2, y: pos.y - radius * 2.2,
            width: radius * 4.4, height: radius * 4.4))
        ctx.fill(glow, with: .color(color.opacity(0.25 * opacity)))

        // Core
        let dot = Path(ellipseIn: CGRect(
            x: pos.x - radius, y: pos.y - radius,
            width: radius * 2, height: radius * 2))
        ctx.fill(dot, with: .color(color.opacity(opacity)))
        ctx.stroke(dot, with: .color(.white.opacity(0.8 * opacity)), lineWidth: 1)

        // Label
        if opacity > 0.5 {
            ctx.draw(
                Text(star.displayName)
                    .font(DS.Font.caption)
                    .foregroundColor(DS.Color.textPrimary.opacity(opacity)),
                at: CGPoint(x: pos.x, y: pos.y - radius - 10)
            )
        }
    }

    // MARK: - Helpers

    private func superscript(_ n: Int) -> String {
        let map: [Character: Character] = [
            "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴",
            "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻"
        ]
        return String(String(n).compactMap { map[$0] })
    }
}

#Preview("Betelgeuse") {
    ScrollView { HRDiagramView(star: .betelgeuse).padding() }
        .background(DS.Color.background)
}

#Preview("Sun + Sirius + Rigel") {
    ScrollView {
        VStack {
            HRDiagramView(star: .sun)
            HRDiagramView(star: .sirius)
            HRDiagramView(star: .rigel)
        }
        .padding()
    }
    .background(DS.Color.background)
}
