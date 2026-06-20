import SwiftUI

/// Visible-spectrum view (~380–700 nm) rendered as a gradient with absorption
/// lines drawn at physically correct wavelengths. The line pattern is driven by
/// the star's Harvard spectral class:
///   • O / B → ionized helium + weak hydrogen
///   • A     → strongest hydrogen Balmer lines
///   • F / G → Ca II H&K, G-band, neutral metals (Fe, Na)
///   • K / M → strong neutral metals + molecular bands (TiO for M)
struct SpectraView: View {

    let star: Star

    // Visible window.
    private let lambdaMin: Double = 380   // nm
    private let lambdaMax: Double = 700   // nm

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                header

                DSCard {
                    VStack(alignment: .leading, spacing: DS.Space.md) {
                        Text("VISIBLE SPECTRUM  380–700 nm")
                            .font(DS.Font.dataCaption)
                            .foregroundStyle(DS.Color.textTertiary)

                        GeometryReader { geo in
                            spectrumBand(width: geo.size.width)
                        }
                        .frame(height: 120)

                        wavelengthAxis
                    }
                }

                DSCard {
                    VStack(alignment: .leading, spacing: DS.Space.sm) {
                        Text("ABSORPTION LINES")
                            .font(DS.Font.dataCaption)
                            .foregroundStyle(DS.Color.textTertiary)
                        explanation
                    }
                }

                Spacer(minLength: DS.Space.xl)
            }
            .padding(DS.Space.xl)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: DS.Space.md) {
            Circle()
                .fill(DS.Color.spectral(star.spectralClass))
                .frame(width: 24, height: 24)
                .shadow(color: DS.Color.spectral(star.spectralClass).opacity(0.7), radius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text("Spectrum of \(star.displayName)")
                    .font(DS.Font.headline)
                    .foregroundStyle(DS.Color.textPrimary)
                Text("Class \(star.parsedSpectralType.label) · \(Int(star.effectiveTemperatureK)) K")
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Color.textSecondary)
            }
        }
    }

    // MARK: - Spectrum band

    private func spectrumBand(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // Continuous visible-light gradient (violet → red).
            LinearGradient(
                stops: gradientStops,
                startPoint: .leading, endPoint: .trailing
            )
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
            // Cooler stars are dimmer at the blue end; warm the overall tint.
            .overlay(
                LinearGradient(
                    colors: [.black.opacity(blueAttenuation), .clear],
                    startPoint: .leading, endPoint: .trailing
                )
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
            )

            // Absorption lines.
            ForEach(lines) { line in
                let x = xFor(line.wavelength, width: width)
                let w = lineWidth(for: line)
                Rectangle()
                    .fill(Color.black.opacity(line.strength))
                    .frame(width: w, height: 120)
                    .position(x: x, y: 60)

                // Label above the band.
                Text(line.label)
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textPrimary)
                    .fixedSize()
                    .position(x: x, y: 6)
            }
        }
    }

    private var wavelengthAxis: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach([400, 450, 500, 550, 600, 650, 700], id: \.self) { nm in
                    let x = xFor(Double(nm), width: geo.size.width)
                    Text("\(nm)")
                        .font(DS.Font.dataCaption)
                        .foregroundStyle(DS.Color.textTertiary)
                        .position(x: x, y: 8)
                }
            }
        }
        .frame(height: 16)
    }

    /// Gradient approximating visible color across 380–700 nm.
    private var gradientStops: [Gradient.Stop] {
        [
            .init(color: Color(hex: 0x2A0A4A), location: 0.00), // 380 violet
            .init(color: Color(hex: 0x3A1AAA), location: 0.12), // ~420
            .init(color: Color(hex: 0x1E50FF), location: 0.25), // ~460 blue
            .init(color: Color(hex: 0x00C0C0), location: 0.40), // ~510 cyan
            .init(color: Color(hex: 0x30D030), location: 0.50), // ~540 green
            .init(color: Color(hex: 0xE8E020), location: 0.66), // ~590 yellow
            .init(color: Color(hex: 0xFF7A1A), location: 0.80), // ~640 orange
            .init(color: Color(hex: 0xD81010), location: 1.00)  // 700 red
        ]
    }

    /// Cool stars emit relatively little blue light → darken the violet end.
    private var blueAttenuation: Double {
        switch star.parsedSpectralType.harvardClass {
        case .O, .B, .A: return 0.0
        case .F:         return 0.1
        case .G:         return 0.25
        case .K:         return 0.45
        case .M, .carbon, .sClass: return 0.65
        default:         return 0.2
        }
    }

    // MARK: - Mapping

    private func xFor(_ lambda: Double, width: CGFloat) -> CGFloat {
        let frac = (lambda - lambdaMin) / (lambdaMax - lambdaMin)
        return CGFloat(frac) * width
    }

    private func lineWidth(for line: SpectralLine) -> CGFloat {
        line.isBand ? 10 : 2
    }

    // MARK: - Line model

    private struct SpectralLine: Identifiable {
        let id = UUID()
        let wavelength: Double   // nm
        let label: String        // element / feature
        let strength: Double     // 0..1 opacity (line depth)
        var isBand: Bool = false // molecular band (wide)
    }

    /// The absorption-line set for this star's class.
    private var lines: [SpectralLine] {
        let c = star.parsedSpectralType.harvardClass
        // Balmer series (always present, strength varies by class).
        let halpha = 656.3, hbeta = 486.1, hgamma = 434.0, hdelta = 410.2
        let caK = 393.4, caH = 396.8       // Ca II H & K
        let gBand = 430.0                  // CH G-band
        let naD = 589.3                    // Na I D
        let feA = 527.0, feB = 438.0       // representative Fe blends
        let tio1 = 476.0, tio2 = 517.0, tio3 = 567.0, tio4 = 619.0  // TiO bands

        switch c {
        case .O, .B:
            // Hot: ionized He + weak/medium hydrogen.
            return [
                SpectralLine(wavelength: 447.1, label: "He", strength: 0.7),
                SpectralLine(wavelength: 402.6, label: "He", strength: 0.6),
                SpectralLine(wavelength: 587.6, label: "He", strength: 0.55),
                SpectralLine(wavelength: halpha, label: "Hα", strength: 0.45),
                SpectralLine(wavelength: hbeta, label: "Hβ", strength: 0.4),
                SpectralLine(wavelength: hgamma, label: "Hγ", strength: 0.35)
            ]
        case .A:
            // Strongest hydrogen Balmer lines.
            return [
                SpectralLine(wavelength: halpha, label: "Hα", strength: 0.85),
                SpectralLine(wavelength: hbeta, label: "Hβ", strength: 0.8),
                SpectralLine(wavelength: hgamma, label: "Hγ", strength: 0.7),
                SpectralLine(wavelength: hdelta, label: "Hδ", strength: 0.6),
                SpectralLine(wavelength: caK, label: "Ca II", strength: 0.3)
            ]
        case .F, .G:
            // Ca II H&K dominate, G-band + metals strengthen.
            return [
                SpectralLine(wavelength: caK, label: "Ca II K", strength: 0.8),
                SpectralLine(wavelength: caH, label: "Ca II H", strength: 0.75),
                SpectralLine(wavelength: gBand, label: "G-band", strength: 0.55),
                SpectralLine(wavelength: hbeta, label: "Hβ", strength: 0.45),
                SpectralLine(wavelength: halpha, label: "Hα", strength: 0.4),
                SpectralLine(wavelength: naD, label: "Na", strength: 0.5),
                SpectralLine(wavelength: feA, label: "Fe", strength: 0.4),
                SpectralLine(wavelength: feB, label: "Fe", strength: 0.35)
            ]
        case .K:
            // Strong neutral metals; hydrogen weak.
            return [
                SpectralLine(wavelength: caK, label: "Ca II", strength: 0.75),
                SpectralLine(wavelength: naD, label: "Na", strength: 0.7),
                SpectralLine(wavelength: feA, label: "Fe", strength: 0.6),
                SpectralLine(wavelength: feB, label: "Fe", strength: 0.55),
                SpectralLine(wavelength: gBand, label: "G-band", strength: 0.5),
                SpectralLine(wavelength: 422.7, label: "Ca", strength: 0.5)
            ]
        case .M, .sClass, .carbon:
            // Molecular bands (TiO) + strong metals.
            return [
                SpectralLine(wavelength: tio1, label: "TiO", strength: 0.55, isBand: true),
                SpectralLine(wavelength: tio2, label: "TiO", strength: 0.65, isBand: true),
                SpectralLine(wavelength: tio3, label: "TiO", strength: 0.7, isBand: true),
                SpectralLine(wavelength: tio4, label: "TiO", strength: 0.7, isBand: true),
                SpectralLine(wavelength: naD, label: "Na", strength: 0.65),
                SpectralLine(wavelength: 422.7, label: "Ca", strength: 0.5)
            ]
        default:
            return [
                SpectralLine(wavelength: halpha, label: "Hα", strength: 0.5),
                SpectralLine(wavelength: caK, label: "Ca II", strength: 0.4)
            ]
        }
    }

    // MARK: - Explanation

    private var explanation: some View {
        Text(explanationText)
            .font(DS.Font.body)
            .foregroundStyle(DS.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var explanationText: String {
        let c = star.parsedSpectralType.harvardClass
        let name = star.displayName
        switch c {
        case .O, .B:
            return "\(name) is so hot that hydrogen is largely ionized, so its Balmer lines are only moderate. Instead, lines of ionized and neutral helium stand out — a signature of the hottest stars (≳10,000 K)."
        case .A:
            return "At roughly 7,500–10,000 K, hydrogen sits in the ideal state to absorb visible light, so \(name) shows the deepest hydrogen Balmer lines (Hα, Hβ, Hγ, Hδ) of any spectral class. Metal lines are weak."
        case .F, .G:
            return "\(name) is cool enough for singly-ionized calcium to dominate: the Ca II H & K lines are the strongest features, joined by the CH G-band and neutral metals like iron and sodium. Hydrogen lines have faded relative to A stars."
        case .K:
            return "In \(name)'s cooler atmosphere, neutral metals (iron, calcium, sodium) produce a dense forest of absorption lines while hydrogen is weak — characteristic of orange K-type stars."
        case .M:
            return "\(name) is cool enough (≲3,700 K) for molecules to survive in its atmosphere. Broad titanium-oxide (TiO) absorption bands carve up the spectrum, alongside strong neutral-metal lines — the hallmark of red M-type stars."
        case .carbon:
            return "\(name) is a carbon star: its spectrum is dominated by broad carbon-molecule bands (C₂, CN) rather than the TiO of normal M stars."
        default:
            return "\(name)'s spectrum shows a blend of hydrogen and metal absorption lines whose relative strengths encode its surface temperature."
        }
    }
}

#Preview("Sirius (A1V — strong H)") {
    SpectraView(star: .sirius)
        .background(DS.Color.background)
        .preferredColorScheme(.dark)
}

#Preview("Betelgeuse (M2 — TiO bands)") {
    SpectraView(star: .betelgeuse)
        .background(DS.Color.background)
        .preferredColorScheme(.dark)
}

#Preview("Sun (G2 — Ca II)") {
    SpectraView(star: .sun)
        .background(DS.Color.background)
        .preferredColorScheme(.dark)
}
