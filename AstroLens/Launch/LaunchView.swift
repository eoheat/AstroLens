import SwiftUI
import CoreLocation

/// Where the launch screen can send the user next.
enum LaunchDestination {
    case sky, journal, physics
}

// MARK: - Deterministic RNG

/// A tiny linear-congruential generator. Seeding it with a constant makes the
/// star field render identically on every pass (no jitter between redraws / on
/// rotation), which is what we want for a fixed cinematic backdrop.
struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

private extension SeededRandomNumberGenerator {
    /// Uniform Double in [0, 1).
    mutating func unit() -> Double {
        Double(next() >> 11) * (1.0 / 9007199254740992.0)
    }
    /// Uniform Double in [lo, hi).
    mutating func range(_ lo: Double, _ hi: Double) -> Double {
        lo + unit() * (hi - lo)
    }
}

// MARK: - Location wrapper

/// Minimal CoreLocation wrapper used only to drive the launch sequence's gate.
/// Intentionally standalone (does not touch AppServices) so the launch screen
/// has no upstream dependencies.
final class LaunchLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var resolved = false
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
    }

    /// Request permission if undetermined; otherwise we already have an answer.
    func requestIfNeeded() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default:
            resolved = true
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .notDetermined {
            resolved = true
        }
    }
}

// MARK: - Launch screen

struct LaunchView: View {
    let onNavigate: (LaunchDestination) -> Void

    @StateObject private var location = LaunchLocationManager()

    @State private var showStars = false
    @State private var showSaturn = false
    @State private var showName = false
    @State private var showTagline = false
    @State private var showButtons = false

    private static let backgroundColor = Color(hex: 0x02010A)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                // 1. Solid deep-space base.
                Self.backgroundColor
                    .ignoresSafeArea()

                // 2. Nebula clouds (GPU-composited as one layer).
                NebulaBackground(size: geo.size)
                    .ignoresSafeArea()

                // 3. Seeded star field.
                StarFieldCanvas()
                    .opacity(showStars ? 1 : 0)
                    .ignoresSafeArea()

                // 4. Saturn — fills the full screen (no rigid frame) so its
                // Canvas shares the exact same coordinate space as the star
                // field; that keeps the star keep-out hole concentric with the
                // planet on notched devices.
                SaturnIllustration()
                    .opacity(showSaturn ? 1 : 0)
                    .offset(y: showSaturn ? 0 : 40)
                    .ignoresSafeArea()

                // 5. Bottom vignette so the controls sit on clean dark. Stays
                // fully clear until ~80% down (the spec's "bottom 20%"), then
                // ramps to the solid base colour.
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.80),
                        .init(color: Self.backgroundColor.opacity(0.85), location: 0.92),
                        .init(color: Self.backgroundColor, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                // 6–8. Foreground text + controls.
                VStack(spacing: 0) {
                    Spacer().frame(height: h * 0.12)

                    // 6. App name.
                    Text("AstroLens")
                        .font(DS.Font.titleLarge)
                        .foregroundStyle(.white)
                        .tracking(3)
                        .shadow(color: Self.backgroundColor.opacity(0.6), radius: 8)
                        .opacity(showName ? 1 : 0)

                    // 7. Tagline.
                    Text("Point. Tap. Understand.")
                        .font(DS.Font.body)
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.top, DS.Space.sm)
                        .opacity(showTagline ? 1 : 0)

                    Spacer()

                    // 8. Navigation buttons.
                    navButtons
                        .opacity(showButtons ? 1 : 0)
                        .offset(y: showButtons ? 0 : 20)
                        .padding(.bottom, DS.Space.xl)
                }
                .frame(width: w, height: h)
            }
        }
        .background(Self.backgroundColor.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            // Kick off permission immediately; never block the visuals on it.
            location.requestIfNeeded()
            await runIntroSequence()
        }
        .onChange(of: location.resolved) { _, resolved in
            if resolved {
                revealButtons()
            }
        }
    }

    // MARK: Buttons

    private var navButtons: some View {
        HStack(spacing: DS.Space.lg) {
            NavPillButton(symbol: "sparkles", label: "Sky", accent: true) {
                onNavigate(.sky)
            }
            NavPillButton(symbol: "book", label: "Journal", accent: false) {
                onNavigate(.journal)
            }
            NavPillButton(symbol: "atom", label: "Physics", accent: false) {
                onNavigate(.physics)
            }
        }
        // Screen-edge margin so the three 100pt-min pills + 16pt gaps (≈332pt)
        // never touch the bezel — fits comfortably down to a 375pt iPhone SE.
        .padding(.horizontal, DS.Space.md)
    }

    // MARK: Sequence

    private func runIntroSequence() async {
        // 0.0s — stars fade in over 1.0s.
        withAnimation(.easeIn(duration: 1.0)) { showStars = true }

        // 0.25s — Saturn rises + fades in over 1.4s.
        try? await Task.sleep(nanoseconds: 250_000_000)
        withAnimation(.easeOut(duration: 1.4)) { showSaturn = true }

        // 0.6s — name.
        try? await Task.sleep(nanoseconds: 350_000_000)
        withAnimation(.easeOut(duration: 0.7)) { showName = true }

        // 0.9s — tagline.
        try? await Task.sleep(nanoseconds: 300_000_000)
        withAnimation(.easeOut(duration: 0.7)) { showTagline = true }

        // 2.5s — buttons (whichever comes first: permission resolved or this).
        try? await Task.sleep(nanoseconds: 1_600_000_000)
        revealButtons()
    }

    private func revealButtons() {
        guard !showButtons else { return }
        withAnimation(.easeIn(duration: 0.5)) { showButtons = true }
    }
}

// MARK: - Nav pill

private struct NavPillButton: View {
    let symbol: String
    let label: String
    let accent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: symbol)
                Text(label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .font(DS.Font.headline)
            .foregroundStyle(.white)
            .frame(minWidth: 100, minHeight: 44)
            .background(DS.Color.surface, in: Capsule())
            .overlay(
                Capsule().stroke(
                    accent ? DS.Color.accent.opacity(0.7) : DS.Color.hairline,
                    lineWidth: 1
                )
            )
            .shadow(
                color: accent ? DS.Color.accent.opacity(0.6) : .clear,
                radius: accent ? 8 : 0
            )
        }
        .buttonStyle(PressableButtonStyle())
    }
}

private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Nebula

/// Stacked blurred ellipses composited on the GPU. Positions are expressed as
/// fractions of the available size so there is no layout shift on small devices.
private struct NebulaBackground: View {
    let size: CGSize

    var body: some View {
        let w = size.width
        let h = size.height

        ZStack {
            Color(hex: 0x02010A)

            // Milky Way band — wide faint diagonal sweep.
            Ellipse()
                .fill(Color(hex: 0x8090C0).opacity(0.08))
                .frame(width: w * 1.6, height: h * 0.42)
                .blur(radius: 50)
                .rotationEffect(.degrees(25))
                .position(x: w * 0.5, y: h * 0.5)

            // Large clouds (soft, low opacity).
            cloud(0x1A0A4A, w * 0.78, h * 0.33, blur: 110, op: 0.70, x: 0.20, y: 0.22, in: size)
            cloud(0x0A1A5A, w * 0.72, h * 0.26, blur: 100, op: 0.50, x: 0.82, y: 0.20, in: size)
            cloud(0x3A0A2A, w * 0.82, h * 0.37, blur: 120, op: 0.45, x: 0.84, y: 0.80, in: size)
            cloud(0x0A2A3A, w * 0.66, h * 0.26, blur: 100, op: 0.35, x: 0.16, y: 0.82, in: size)
            cloud(0x2A1A0A, w * 0.52, h * 0.24, blur: 90,  op: 0.30, x: 0.66, y: 0.52, in: size) // warm glow near Saturn

            // Bright highlights.
            cloud(0x6030C0, w * 0.21, h * 0.08, blur: 40, op: 0.50, x: 0.20, y: 0.20, in: size)
            cloud(0xE8F0FF, w * 0.16, h * 0.05, blur: 30, op: 0.35, x: 0.82, y: 0.18, in: size)
            cloud(0xC04010, w * 0.31, h * 0.11, blur: 60, op: 0.25, x: 0.84, y: 0.82, in: size)
        }
        .frame(width: w, height: h)
        .drawingGroup()
    }

    private func cloud(_ hex: UInt32, _ cw: CGFloat, _ ch: CGFloat, blur: CGFloat, op: Double,
                       x: CGFloat, y: CGFloat, in size: CGSize) -> some View {
        Ellipse()
            .fill(Color(hex: hex).opacity(op))
            .frame(width: cw, height: ch)
            .blur(radius: blur)
            .position(x: size.width * x, y: size.height * y)
    }
}

// MARK: - Star field

private struct StarFieldCanvas: View {
    private struct StarSpec {
        let point: CGPoint        // fractional position in [0,1]
        let radius: CGFloat
        let color: Color
        let bright: Bool
        let spikes: Bool
    }

    var body: some View {
        Canvas { ctx, size in
            let stars = Self.layout(in: size)
            // Bright-star glows first (behind everything).
            for s in stars where s.bright {
                drawGlow(&ctx, star: s, size: size)
            }
            // Then the cores.
            for s in stars {
                drawCore(&ctx, star: s, size: size)
            }
            // Diffraction spikes on top for the chosen few.
            for s in stars where s.spikes {
                drawSpikes(&ctx, star: s, size: size)
            }
        }
    }

    // MARK: drawing

    private func pointFor(_ s: StarSpec, _ size: CGSize) -> CGPoint {
        CGPoint(x: s.point.x * size.width, y: s.point.y * size.height)
    }

    private func drawCore(_ ctx: inout GraphicsContext, star s: StarSpec, size: CGSize) {
        let c = pointFor(s, size)
        let r = s.radius
        let dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.fill(dot, with: .color(s.color))
    }

    private func drawGlow(_ ctx: inout GraphicsContext, star s: StarSpec, size: CGSize) {
        let c = pointFor(s, size)
        let r = s.radius

        func halo(_ mult: CGFloat, _ color: Color) {
            let rr = r * mult
            let path = Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2))
            ctx.fill(path, with: .radialGradient(
                Gradient(colors: [color, .clear]),
                center: c, startRadius: 0, endRadius: rr))
        }
        halo(9.0, .white.opacity(0.06))
        halo(5.0, .white.opacity(0.15))
        halo(2.5, s.color.opacity(0.4))
    }

    private func drawSpikes(_ ctx: inout GraphicsContext, star s: StarSpec, size: CGSize) {
        let c = pointFor(s, size)
        let len: CGFloat = 20
        var path = Path()
        path.move(to: CGPoint(x: c.x - len, y: c.y))
        path.addLine(to: CGPoint(x: c.x + len, y: c.y))
        path.move(to: CGPoint(x: c.x, y: c.y - len))
        path.addLine(to: CGPoint(x: c.x, y: c.y + len))
        ctx.stroke(path, with: .color(.white.opacity(0.3)),
                   style: StrokeStyle(lineWidth: 0.5, lineCap: .round))
    }

    // MARK: layout (deterministic)

    /// 180 stars placed once with a fixed seed. The Saturn keep-out ellipse is
    /// centered on the planet (0.5 w, 0.52 h) and samples inside it are rejected.
    private static func layout(in size: CGSize) -> [StarSpec] {
        var rng = SeededRandomNumberGenerator(seed: 42)

        // Keep-out ellipse, in fractional coords relative to the live size.
        let exclude = CGPoint(x: 0.5, y: 0.52)
        let exRX = size.width  > 0 ? (130.0 / size.width)  : 0.35   // 260pt wide → ±130
        let exRY = size.height > 0 ? (120.0 / size.height) : 0.18   // 240pt tall → ±120

        func outside(_ x: Double, _ y: Double) -> Bool {
            let dx = (x - exclude.x) / exRX
            let dy = (y - exclude.y) / exRY
            return dx * dx + dy * dy > 1.0
        }

        func sampleOutside() -> CGPoint {
            for _ in 0..<32 {
                let x = rng.unit()
                let y = rng.unit()
                if outside(x, y) { return CGPoint(x: x, y: y) }
            }
            // Fallback (essentially never hit): force into the top band, which
            // lies entirely above the keep-out ellipse, then guarantee it's out.
            var x = rng.unit()
            var y = rng.range(0.0, 0.18)
            if !outside(x, y) { x = 0.05; y = 0.05 }
            return CGPoint(x: x, y: y)
        }

        func weightedColor() -> Color {
            let r = rng.unit()
            switch r {
            case ..<0.45: return Color(hex: 0xFFFFFF) // white 45%
            case ..<0.70: return Color(hex: 0xC8D8FF) // blue-white 25%
            case ..<0.85: return Color(hex: 0xFFF4D0) // warm cream 15%
            case ..<0.95: return Color(hex: 0x90B8FF) // pale blue 10%
            default:      return Color(hex: 0xFFD0A0) // soft orange 5%
            }
        }

        var stars: [StarSpec] = []
        stars.reserveCapacity(180)

        // 140 tiny.
        for _ in 0..<140 {
            stars.append(StarSpec(
                point: sampleOutside(),
                radius: CGFloat(rng.range(0.6, 1.0)),
                color: weightedColor(),
                bright: false, spikes: false))
        }
        // 30 medium.
        for _ in 0..<30 {
            stars.append(StarSpec(
                point: sampleOutside(),
                radius: CGFloat(rng.range(1.2, 1.8)),
                color: weightedColor(),
                bright: false, spikes: false))
        }
        // 10 bright (glow). The 3 with the LARGEST radius — the genuinely
        // brightest — also get diffraction spikes. (Generation order isn't
        // brightness order, so pick by radius in a second pass.)
        var bright: [StarSpec] = []
        for _ in 0..<10 {
            bright.append(StarSpec(
                point: sampleOutside(),
                radius: CGFloat(rng.range(2.0, 3.0)),
                color: weightedColor(),
                bright: true,
                spikes: false))
        }
        let spikedIndices = Set(
            bright.indices.sorted { bright[$0].radius > bright[$1].radius }.prefix(3)
        )
        for (i, s) in bright.enumerated() {
            stars.append(StarSpec(point: s.point, radius: s.radius, color: s.color,
                                  bright: true, spikes: spikedIndices.contains(i)))
        }

        return stars
    }
}

#Preview {
    LaunchView(onNavigate: { _ in })
}
