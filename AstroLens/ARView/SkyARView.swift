import SwiftUI
import ARKit
import SceneKit

/// The AR sky screen: a live camera passthrough background with catalog stars
/// overlaid at their true sky positions, driven by `SkyAlignmentEngine`.
///
/// ARKit here is used only for the camera feed (world tracking is configured
/// but the star positioning comes entirely from device attitude + location +
/// sidereal time, not ARKit's world map). On the Simulator — where there is no
/// camera or device motion — we fall back to a plain dark background so the
/// overlay and UI still run.
struct SkyARView: View {
    @EnvironmentObject var services: AppServices
    @StateObject private var engine = SkyAlignmentEngine()

    @State private var viewSize: CGSize = .zero
    @State private var selectedStar: Star?
    @State private var calibrating = false

    /// Saturn's position, refreshed off the render path (see `loadSaturn`).
    @State private var saturnPosition: SaturnPosition?
    @State private var showSaturnDetail = false

    init() {}

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Camera background (or dark fallback in Simulator).
                CameraBackground()
                    .ignoresSafeArea()

                // Star overlay layer.
                StarOverlayRenderer(
                    stars: engine.starsInView(),
                    engine: engine,
                    size: geo.size,
                    onTap: handleTap
                )
                .allowsHitTesting(true)

                // Planet overlay layer — drawn above the stars so the ringed
                // Saturn glyph stays prominent and reliably tappable.
                PlanetOverlayRenderer(
                    saturn: saturnPosition,
                    engine: engine,
                    size: geo.size,
                    onTap: { showSaturnDetail = true }
                )
                .allowsHitTesting(true)
                .sheet(isPresented: $showSaturnDetail) {
                    if let saturnPosition {
                        SaturnDetailSheet(saturn: saturnPosition)
                            .presentationDetents([.medium, .large])
                    }
                }

                // Status + controls.
                statusOverlay
            }
            .background(DS.Color.background.ignoresSafeArea())
            .onAppear { configure(size: geo.size) }
            .onChange(of: geo.size) { _, newSize in
                viewSize = newSize
                engine.screenSize = newSize
            }
            .task { await loadSaturn() }
            .onDisappear { engine.stop() }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $selectedStar) { star in
            // Pass AppServices through — StarDetailSheet reads it from env.
            StarDetailSheet(star: star)
                .environmentObject(services)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: Wiring

    private func configure(size: CGSize) {
        viewSize = size
        engine.screenSize = size
        engine.starQuery = services.starQuery
        services.alignment = engine          // publish to the rest of the app
        engine.start()
    }

    /// Fetches Saturn once on appear and then refreshes every 10 minutes.
    /// Saturn drifts only ~2 arcmin/day, so this coarse poll keeps the overlay
    /// current without ever touching the network on the render path. The loop is
    /// tied to `.task`, so it cancels automatically when the view disappears.
    private func loadSaturn() async {
        var haveValue = false
        while !Task.isCancelled {
            if let pos = try? await services.planetQuery.saturnPosition() {
                await MainActor.run { saturnPosition = pos }
                haveValue = true
            } else if !haveValue {
                // Belt-and-suspenders: the real ephemeris already falls back
                // internally, but never leave the sky planet-less.
                await MainActor.run { saturnPosition = .offlineFallback }
                haveValue = true
            }
            // 10 minutes.
            try? await Task.sleep(nanoseconds: 600 * 1_000_000_000)
        }
    }

    private func handleTap(_ star: Star) {
        if calibrating {
            // In calibration mode, the user is pointing at a star they can
            // identify — but tapping a glyph already at its computed position
            // wouldn't teach us anything. Instead we calibrate against the
            // *brightest* visible star at its tapped location. We approximate
            // the tapped point with the star's current screen position.
            if let p = engine.screenPosition(for: star) {
                engine.calibrate(knownStar: star, tappedAt: p)
            }
            calibrating = false
        } else {
            selectedStar = star
        }
    }

    // MARK: Status / controls overlay

    private var statusOverlay: some View {
        VStack {
            HStack(alignment: .top) {
                trackingBadge
                Spacer()
                calibrateButton
            }
            Spacer()
            if calibrating {
                calibrationHint
            }
        }
        .padding(DS.Space.lg)
    }

    private var trackingBadge: some View {
        let pointing = engine.currentPointing
        return VStack(alignment: .leading, spacing: DS.Space.xxs) {
            HStack(spacing: DS.Space.xs) {
                Circle()
                    .fill(engine.isTracking ? DS.Color.accent : DS.Color.danger)
                    .frame(width: 8, height: 8)
                Text(engine.isTracking ? "ALIGNED" : "ALIGNING…")
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.textSecondary)
            }
            Text(String(format: "RA %.2fh  Dec %+.1f°", pointing.ra, pointing.dec))
                .font(DS.Font.dataCaption)
                .foregroundStyle(DS.Color.textTertiary)
            if let err = engine.lastError {
                Text(err)
                    .font(DS.Font.dataCaption)
                    .foregroundStyle(DS.Color.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 220, alignment: .leading)
            }
        }
        .padding(DS.Space.sm)
        .background(DS.Color.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: DS.Radius.sm))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).stroke(DS.Color.hairline, lineWidth: 1))
    }

    private var calibrateButton: some View {
        Button {
            calibrating.toggle()
        } label: {
            Image(systemName: calibrating ? "scope" : "location.north.line")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(calibrating ? DS.Color.background : DS.Color.accent)
                .padding(DS.Space.sm)
                .background(
                    Circle().fill(calibrating ? DS.Color.accent : DS.Color.surface.opacity(0.7))
                )
                .overlay(Circle().stroke(DS.Color.hairline, lineWidth: 1))
        }
        .accessibilityLabel("Calibrate compass")
    }

    private var calibrationHint: some View {
        Text("Tap the brightest star you can identify in the sky to correct compass drift.")
            .font(DS.Font.caption)
            .foregroundStyle(DS.Color.textPrimary)
            .multilineTextAlignment(.center)
            .padding(DS.Space.md)
            .frame(maxWidth: .infinity)
            .background(DS.Color.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: DS.Radius.md))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).stroke(DS.Color.accent.opacity(0.5), lineWidth: 1))
    }
}

// MARK: - Camera background (ARKit) with graceful fallback

/// Hosts an `ARSCNView` for the live rear-camera passthrough. When AR world
/// tracking is unsupported (Simulator, no camera), it simply shows a deep-space
/// dark background so the rest of the screen still functions.
private struct CameraBackground: View {
    var body: some View {
        if ARWorldTrackingConfiguration.isSupported {
            ARCameraContainer()
        } else {
            DS.Color.background
        }
    }
}

private struct ARCameraContainer: UIViewRepresentable {
    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.automaticallyUpdatesLighting = true
        view.backgroundColor = UIColor(DS.Color.background)
        // Don't render any SceneKit content — we only want the camera feed.
        view.scene = SCNScene()

        let config = ARWorldTrackingConfiguration()
        // World alignment to gravity+heading is fine; we don't depend on the
        // world map for star placement, but it keeps the feed stable.
        config.worldAlignment = .gravityAndHeading
        view.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}

    static func dismantleUIView(_ uiView: ARSCNView, coordinator: ()) {
        uiView.session.pause()
    }
}

#Preview {
    SkyARView()
        .environmentObject(AppServices.preview)
}
