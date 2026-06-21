import SwiftUI

/// The tapped-Saturn bottom sheet. Single-pane for now (no tabs, no Claude
/// "Ask"), but it speaks the same visual language as `StarDetailSheet`: a leading
/// header, then DS cards of live position data and hardcoded physical facts.
struct SaturnDetailSheet: View {
    let saturn: SaturnPosition

    /// Saturn sits in Aquarius through 2026; it moves slowly enough to hardcode
    /// for the supported epoch (can be derived from RA/Dec later).
    private let constellation = "Aquarius"

    /// Warm cream-yellow used for Saturn's badge, matching the AR glyph.
    private static let cream = Color(red: 0.96, green: 0.88, blue: 0.65)

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(DS.Color.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.lg) {
                    nowCard
                    physicalFactsCard
                    funFactCard
                    Spacer(minLength: DS.Space.xl)
                }
                .padding(DS.Space.xl)
            }
        }
        .background(DS.Color.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("Saturn")
                    .font(DS.Font.titleLarge)
                    .foregroundStyle(DS.Color.textPrimary)
                Spacer()
                planetBadge
            }
            Text("Currently in \(constellation)")
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textSecondary)
            Text(constellation.uppercased())
                .font(DS.Font.dataCaption)
                .foregroundStyle(DS.Color.textTertiary)
        }
        .padding(.horizontal, DS.Space.xl)
        .padding(.top, DS.Space.xl)
        .padding(.bottom, DS.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Echoes `SpectralBadge`'s shape with Saturn's astronomical symbol.
    private var planetBadge: some View {
        Text("♄ PLANET")
            .font(DS.Font.data(13, weight: .semibold))
            .foregroundStyle(Self.cream)
            .padding(.horizontal, DS.Space.sm)
            .padding(.vertical, DS.Space.xs)
            .background(Self.cream.opacity(0.15), in: Capsule())
            .overlay(Capsule().stroke(Self.cream.opacity(0.4), lineWidth: 1))
    }

    // MARK: Cards

    /// Live position + appearance, from the current ephemeris.
    private var nowCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                HStack {
                    DataPoint(label: "Distance",
                              value: String(format: "%.2f", saturn.distanceAU), unit: "AU")
                    Spacer()
                    DataPoint(label: "",
                              value: String(format: "%.2f", saturn.distanceAU * 149.6),
                              unit: "M km")
                }
                Divider().overlay(DS.Color.hairline)
                HStack(alignment: .top) {
                    DataPoint(label: "Apparent mag",
                              value: String(format: "%.1f", saturn.magnitude))
                    Spacer()
                    DataPoint(label: "Angular diameter (with rings)",
                              value: String(format: "%.1f\"", saturn.angularDiameterArcSec))
                }
                Divider().overlay(DS.Color.hairline)
                factLine(
                    "Light travel time",
                    String(format: "Light from Saturn takes %.1f min to reach Earth",
                           saturn.distanceAU * 8.317))
                Divider().overlay(DS.Color.hairline)
                factLine(
                    "Ring tilt",
                    String(format: "%.1f° — rings nearly edge-on", saturn.ringTiltDeg))
            }
        }
    }

    /// Hardcoded physical facts — these don't change with the apparition.
    private var physicalFactsCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                Text("PHYSICAL FACTS")
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)
                specRow("Diameter", "116,460 km · 9.14× Earth")
                Divider().overlay(DS.Color.hairline)
                specRow("Mass", "95.2 Earth masses")
                Divider().overlay(DS.Color.hairline)
                specRow("Orbital period", "29.5 years")
                Divider().overlay(DS.Color.hairline)
                specRow("Known moons", "146")
                Divider().overlay(DS.Color.hairline)
                specRow("Ring system", "Water ice + rock · 7 main rings (A–G)")
            }
        }
    }

    private var funFactCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                Text("DID YOU KNOW?")
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)
                Text("Saturn is the only planet less dense than water — it would float in a large enough ocean.")
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Row builders

    /// A label + sentence row for the verbose, full-width facts.
    private func factLine(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xxs) {
            Text(label.uppercased())
                .font(DS.Font.dataCaption)
                .foregroundStyle(DS.Color.textTertiary)
            Text(value)
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A label-left / value-right spec sheet row.
    private func specRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(DS.Font.body)
                .foregroundStyle(DS.Color.textSecondary)
            Spacer(minLength: DS.Space.md)
            Text(value)
                .font(DS.Font.data(13, weight: .medium))
                .foregroundStyle(DS.Color.textPrimary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    SaturnDetailSheet(saturn: .offlineFallback)
}
