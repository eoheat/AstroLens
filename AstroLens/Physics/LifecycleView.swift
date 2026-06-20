import SwiftUI

/// Illustrated stellar lifecycle timeline.
///
/// The track is: protostar → main sequence → subgiant → red giant/supergiant →
/// endpoint. The endpoint depends on the star's initial mass:
///   • ≲ 8 M☉            → white dwarf  (planetary nebula)
///   • ~8 – 25 M☉        → neutron star (core-collapse supernova)
///   • ≳ 25 M☉           → black hole   (core-collapse supernova)
/// The *current* stage is inferred from the luminosity class / spectral type.
struct LifecycleView: View {

    let star: Star

    var body: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                Text("STELLAR LIFECYCLE")
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)

                timeline

                caption
            }
        }
    }

    // MARK: - Stages

    private enum Stage: Int, CaseIterable {
        case protostar, mainSequence, subgiant, redGiant, endpoint

        var title: String {
            switch self {
            case .protostar:    return "Protostar"
            case .mainSequence: return "Main sequence"
            case .subgiant:     return "Subgiant"
            case .redGiant:     return "Red giant"
            case .endpoint:     return "Endpoint"
            }
        }

        var symbol: String {
            switch self {
            case .protostar:    return "cloud.fill"
            case .mainSequence: return "sun.max.fill"
            case .subgiant:     return "sun.haze.fill"
            case .redGiant:     return "flame.fill"
            case .endpoint:     return "circle.dotted"
            }
        }
    }

    /// Endpoint classification by initial mass.
    private enum Endpoint {
        case whiteDwarf, neutronStar, blackHole

        var title: String {
            switch self {
            case .whiteDwarf:  return "White dwarf"
            case .neutronStar: return "Neutron star"
            case .blackHole:   return "Black hole"
            }
        }

        var symbol: String {
            switch self {
            case .whiteDwarf:  return "circle.fill"
            case .neutronStar: return "smallcircle.filled.circle.fill"
            case .blackHole:   return "circle.circle.fill"
            }
        }
    }

    /// Mass thresholds (initial mass, M☉). Rough but standard.
    private var endpoint: Endpoint {
        let m = star.massSolar ?? estimatedMass
        if m < 8 { return .whiteDwarf }
        if m < 25 { return .neutronStar }
        return .blackHole
    }

    /// Crude mass estimate from spectral class when the catalog omits it, so we
    /// still pick a plausible endpoint. Main-sequence biased.
    private var estimatedMass: Double {
        switch star.parsedSpectralType.harvardClass {
        case .O: return 30
        case .B: return 8
        case .A: return 2.0
        case .F: return 1.3
        case .G: return 1.0
        case .K: return 0.7
        case .M: return 0.3
        default: return 1.0
        }
    }

    /// Which stage the star is in *now*.
    private var currentStage: Stage {
        let t = star.parsedSpectralType
        if t.isSupergiant { return .redGiant }      // supergiants live in the giant/late phase
        if t.isGiant { return .redGiant }
        switch t.luminosityClass {
        case .iv: return .subgiant
        case .vii: return .endpoint                 // already a white dwarf
        default: break
        }
        if t.isWhiteDwarf { return .endpoint }
        return .mainSequence                         // V / VI / unknown dwarfs
    }

    // MARK: - Timeline UI

    private var timeline: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(Stage.allCases.enumerated()), id: \.offset) { idx, stage in
                stageNode(stage)
                if idx < Stage.allCases.count - 1 {
                    Rectangle()
                        .fill(idx < currentStage.rawValue ? DS.Color.accent.opacity(0.6) : DS.Color.hairline)
                        .frame(height: 2)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                }
            }
        }
    }

    @ViewBuilder
    private func stageNode(_ stage: Stage) -> some View {
        let isCurrent = stage == currentStage
        let isPast = stage.rawValue < currentStage.rawValue
        let tint: Color = isCurrent ? DS.Color.spectral(star.spectralClass)
            : (isPast ? DS.Color.accent : DS.Color.textTertiary)
        let label = stage == .endpoint ? endpoint.title : stage.title
        let symbol = stage == .endpoint ? endpoint.symbol : stage.symbol

        VStack(spacing: DS.Space.xs) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(
                    Circle().fill(isCurrent ? tint.opacity(0.2) : DS.Color.surfaceHi)
                )
                .overlay(
                    Circle().stroke(isCurrent ? tint : DS.Color.hairline,
                                    lineWidth: isCurrent ? 2 : 1)
                )
                .shadow(color: isCurrent ? tint.opacity(0.6) : .clear, radius: 8)

            Text(label)
                .font(DS.Font.dataCaption)
                .multilineTextAlignment(.center)
                .foregroundStyle(isCurrent ? DS.Color.textPrimary : DS.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 56)
        }
    }

    // MARK: - Caption

    private var caption: some View {
        Text(fateText)
            .font(DS.Font.body)
            .foregroundStyle(DS.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var fateText: String {
        let name = star.displayName
        let m = star.massSolar
        let massStr = m.map { String(format: "%.1f", $0) } ?? "an estimated"
        let stageDesc: String
        switch currentStage {
        case .protostar:    stageDesc = "is still contracting as a protostar"
        case .mainSequence: stageDesc = "is fusing hydrogen on the main sequence"
        case .subgiant:     stageDesc = "has begun to evolve off the main sequence as a subgiant"
        case .redGiant:
            stageDesc = star.parsedSpectralType.isSupergiant
                ? "is a swollen supergiant late in its life"
                : "has swollen into a red giant"
        case .endpoint:     stageDesc = "is already a stellar remnant"
        }

        switch endpoint {
        case .whiteDwarf:
            return "At \(massStr) M☉, \(name) \(stageDesc). It will shed its outer layers as a planetary nebula, leaving behind a white dwarf that slowly cools over billions of years."
        case .neutronStar:
            return "At \(massStr) M☉, \(name) \(stageDesc). Its core will collapse in a supernova, leaving an ultra-dense neutron star."
        case .blackHole:
            return "At \(massStr) M☉, \(name) \(stageDesc). Its massive core will collapse in a supernova, and gravity will crush the remnant into a black hole."
        }
    }
}

#Preview("Betelgeuse (supergiant → ?)") {
    ScrollView { LifecycleView(star: .betelgeuse).padding() }
        .background(DS.Color.background)
}

#Preview("Sun / Sirius / Rigel") {
    ScrollView {
        VStack(spacing: DS.Space.lg) {
            LifecycleView(star: .sun)
            LifecycleView(star: .sirius)
            LifecycleView(star: .rigel)
        }
        .padding()
    }
    .background(DS.Color.background)
}
