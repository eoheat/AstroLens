import SwiftUI

/// The tapped-star bottom sheet — the main reference UI. Tabbed container that
/// each module fills in:
///   • Overview  → owned here (Agent 0)
///   • Physics   → PhysicsTabView   (Physics module)
///   • Spectra   → SpectraView      (Physics module)
///   • Ask       → ClaudeQAView     (AI module)
///
/// Auto-logs to the journal when opened, and tracks which tabs were viewed.
struct StarDetailSheet: View {
    let star: Star
    @EnvironmentObject private var services: AppServices
    @State private var tab: DetailTab = .overview
    @State private var viewedTabs: Set<DetailTab> = [.overview]
    @State private var didLog = false

    enum DetailTab: String, CaseIterable, Identifiable {
        case overview = "Overview"
        case physics  = "Physics"
        case spectra  = "Spectra"
        case ask      = "Ask"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
            Divider().overlay(DS.Color.hairline)
            TabView(selection: $tab) {
                OverviewTabView(star: star).tag(DetailTab.overview)
                PhysicsTabView(star: star).tag(DetailTab.physics)
                SpectraView(star: star).tag(DetailTab.spectra)
                ClaudeQAView(star: star, chat: services.chat).tag(DetailTab.ask)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(DS.Color.background.ignoresSafeArea())
        .onChange(of: tab) { _, newValue in viewedTabs.insert(newValue) }
        .onAppear(perform: autoLog)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(star.displayName)
                    .font(DS.Font.titleLarge)
                    .foregroundStyle(DS.Color.textPrimary)
                Spacer()
                SpectralBadge(spectralClass: star.spectralClass)
            }
            if let subtitle = star.subtitle {
                Text(subtitle)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Color.textSecondary)
            }
            if let constellation = star.constellation {
                Text(constellation.uppercased())
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textTertiary)
            }
        }
        .padding(.horizontal, DS.Space.xl)
        .padding(.top, DS.Space.xl)
        .padding(.bottom, DS.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tabBar: some View {
        HStack(spacing: DS.Space.lg) {
            ForEach(DetailTab.allCases) { t in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { tab = t }
                } label: {
                    Text(t.rawValue)
                        .font(DS.Font.headline)
                        .foregroundStyle(tab == t ? DS.Color.accent : DS.Color.textTertiary)
                        .padding(.bottom, DS.Space.sm)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(tab == t ? DS.Color.accent : .clear)
                                .frame(height: 2)
                        }
                }
            }
            Spacer()
        }
        .padding(.horizontal, DS.Space.xl)
        .padding(.top, DS.Space.sm)
    }

    private func autoLog() {
        guard !didLog else { return }
        didLog = true
        services.logger.log(star, note: nil)
    }
}

/// Overview tab — owned by Foundation. Name, distance, magnitude, spectral class.
struct OverviewTabView: View {
    let star: Star
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                DSCard {
                    VStack(alignment: .leading, spacing: DS.Space.lg) {
                        HStack {
                            DataPoint(label: "Apparent mag", value: String(format: "%.2f", star.magnitude))
                            Spacer()
                            DataPoint(label: "Absolute mag", value: String(format: "%.2f", star.absMagnitude))
                        }
                        Divider().overlay(DS.Color.hairline)
                        HStack {
                            DataPoint(label: "Distance", value: String(format: "%.1f", star.distanceLy), unit: "ly")
                            Spacer()
                            DataPoint(label: "", value: String(format: "%.1f", star.distanceParsecs), unit: "pc")
                        }
                    }
                }

                DSCard {
                    VStack(alignment: .leading, spacing: DS.Space.sm) {
                        Text("SPECTRAL CLASS")
                            .font(DS.Font.dataCaption)
                            .foregroundStyle(DS.Color.textTertiary)
                        HStack(spacing: DS.Space.md) {
                            Circle()
                                .fill(DS.Color.spectral(star.spectralClass))
                                .frame(width: 28, height: 28)
                                .shadow(color: DS.Color.spectral(star.spectralClass).opacity(0.7), radius: 8)
                            VStack(alignment: .leading) {
                                Text(star.parsedSpectralType.label)
                                    .font(DS.Font.dataValue)
                                    .foregroundStyle(DS.Color.textPrimary)
                                Text(classDescription)
                                    .font(DS.Font.caption)
                                    .foregroundStyle(DS.Color.textSecondary)
                            }
                        }
                    }
                }
                Spacer(minLength: DS.Space.xl)
            }
            .padding(DS.Space.xl)
        }
    }

    private var classDescription: String {
        let t = star.parsedSpectralType
        var parts: [String] = []
        switch t.harvardClass {
        case .O: parts.append("Hot blue star")
        case .B: parts.append("Blue-white star")
        case .A: parts.append("White star")
        case .F: parts.append("Yellow-white star")
        case .G: parts.append("Yellow star")
        case .K: parts.append("Orange star")
        case .M: parts.append("Red star")
        case .whiteDwarf: parts.append("White dwarf")
        case .wolfRayet: parts.append("Wolf-Rayet star")
        case .carbon: parts.append("Carbon star")
        case .sClass: parts.append("S-type star")
        case .unknown: parts.append("Star")
        }
        if t.isSupergiant { parts.append("supergiant") }
        else if t.isGiant { parts.append("giant") }
        else if t.isMainSequence { parts.append("main sequence") }
        return parts.joined(separator: ", ")
    }
}

#Preview {
    StarDetailSheet(star: .betelgeuse)
        .environmentObject(AppServices.preview)
}
