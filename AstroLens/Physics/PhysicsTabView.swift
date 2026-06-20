import SwiftUI

/// Physics tab content: key stellar quantities, then the HR diagram and the
/// lifecycle timeline. (The Spectra tab is shown separately by the shell.)
struct PhysicsTabView: View {

    let star: Star

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                quantitiesCard
                HRDiagramView(star: star)
                LifecycleView(star: star)
                Spacer(minLength: DS.Space.xl)
            }
            .padding(DS.Space.xl)
        }
    }

    // MARK: - Quantities

    private var quantitiesCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                Text("FUNDAMENTAL PROPERTIES")
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)

                HStack(alignment: .top) {
                    DataPoint(label: "Surface temp",
                              value: tempString, unit: "K")
                    Spacer()
                    DataPoint(label: "Luminosity",
                              value: lumString, unit: "L☉")
                }
                Divider().overlay(DS.Color.hairline)
                HStack(alignment: .top) {
                    DataPoint(label: "Radius",
                              value: optString(star.radiusSolar, decimals: 2), unit: "R☉")
                    Spacer()
                    DataPoint(label: "Mass",
                              value: optString(star.massSolar, decimals: 2), unit: "M☉")
                }
            }
        }
    }

    // MARK: - Formatting

    /// Effective temperature is always available (catalog or spectral estimate).
    private var tempString: String {
        String(format: "%.0f", star.effectiveTemperatureK)
    }

    /// Luminosity: catalog value, else derived from absolute magnitude.
    private var lumString: String {
        let l = star.luminosity ?? pow(10.0, (4.83 - star.absMagnitude) / 2.5)
        if l >= 1000 { return String(format: "%.0f", l) }
        if l >= 1 { return String(format: "%.2f", l) }
        return String(format: "%.4f", l)
    }

    /// "—" for missing optionals.
    private func optString(_ value: Double?, decimals: Int) -> String {
        guard let value else { return "—" }
        return String(format: "%.\(decimals)f", value)
    }
}

#Preview("Betelgeuse") {
    PhysicsTabView(star: .betelgeuse)
        .background(DS.Color.background)
        .preferredColorScheme(.dark)
}

#Preview("Sun") {
    PhysicsTabView(star: .sun)
        .background(DS.Color.background)
        .preferredColorScheme(.dark)
}
