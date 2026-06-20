# AstroLens — Master Prompt

## Project Vision

AstroLens is a native iOS AR astronomy app that lets you point your phone at the night sky and get real astrophysics — not trivia. Tap any star and see its spectral class, where it sits on the HR diagram, its lifecycle stage, surface temperature, luminosity, and absorption spectra. It's built for people who want to actually understand what they're looking at, not just name it.

A secondary feature is the **Observation Journal**: every celestial object you inspect gets logged automatically with a timestamp, your location, sky conditions, and the physics data you viewed. Over time it becomes a personal record of your astronomy sessions.

This is a tech exploration project — the goal is to get deep on ARKit, CoreMotion sensor fusion, SwiftUI custom rendering, astronomy data pipelines, and optionally the Claude API for AI-powered Q&A.

---

## Tech Stack

| Layer | Choice | Why |
|---|---|---|
| AR + Camera | ARKit (iOS) | Best mobile AR framework; handles camera + world tracking |
| Sensor Fusion | CoreLocation + CoreMotion | GPS + gyroscope + accelerometer + compass for sky alignment |
| UI | SwiftUI | Fast, composable, great for custom overlays |
| Star Data | HYG Star Database (CSV/SQLite) | 120k stars with RA/Dec, spectral type, magnitude, distance |
| Sky Ephemeris | Stellarium Web API or AstroLib | Real-time sky position calculations |
| Persistence | SwiftData (iOS 17+) | Journal storage, observation logs |
| AI Q&A (optional) | Claude API (claude-sonnet-4-6) | Freeform physics questions about any star |
| Charts | Custom SwiftUI Canvas | HR diagram needs log-log scale + color mapping — no stock chart lib |

---

## App Structure

```
AstroLens/
├── ARView/
│   ├── SkyARView.swift              # Main ARKit camera view
│   ├── StarOverlayRenderer.swift    # Draws star labels + constellation lines
│   └── SkyAlignmentEngine.swift    # Sensor fusion: maps screen coords → RA/Dec
├── StarData/
│   ├── HYGDatabase.swift           # Loads + queries the star catalog
│   ├── SkyQueryEngine.swift        # "What stars are in this cone of sky?" (KD-tree)
│   └── StarModel.swift             # Data model: name, spectral class, temp, lum, etc.
├── Physics/
│   ├── HRDiagramView.swift         # Custom SwiftUI HR diagram renderer
│   ├── LifecycleView.swift         # Stellar lifecycle stage visualization
│   └── SpectraView.swift           # Absorption line spectrum display
├── Journal/
│   ├── ObservationLog.swift        # SwiftData model for logged observations
│   ├── JournalView.swift           # Browse past sessions
│   └── ObservationDetailView.swift # Full detail for a single logged object
├── AI/
│   └── ClaudeQAView.swift          # Optional: ask freeform physics questions
└── Shared/
    ├── StarDetailSheet.swift        # Tapped-star bottom sheet (main UI)
    └── DesignSystem.swift           # Colors, fonts, spacing tokens
```

---

## Core Features

### 1. Live Sky AR View
- Camera feed with real-time star overlay
- Dots sized by apparent magnitude; color-coded by spectral class (O=blue, M=red)
- Constellation line overlays (toggleable)
- Planet markers with orbital data
- Updates as phone moves — smooth, low-latency

### 2. Star Detail Sheet (tap any star)
When a user taps a star, a bottom sheet slides up with tabbed sections:

**Overview tab**
- Common name + Bayer designation (e.g., "Betelgeuse / α Orionis")
- Constellation, distance (ly + parsecs), apparent magnitude
- Spectral class badge (color-coded)

**Physics tab**
- Surface temperature (K)
- Luminosity (L☉)
- Radius (R☉)
- Mass (M☉)
- HR Diagram: animated dot placement on a custom log-log canvas, labeled axes
- Lifecycle stage: illustrated timeline (protostar → MS → subgiant → red giant → endpoint)

**Spectra tab**
- Absorption line visualization across visible spectrum
- Lines labeled by element (H, He, Ca, Fe, etc.)
- Brief explanation of what the pattern means physically

**Ask tab (Claude API)**
- Freeform text input: "Why is this star so much larger than the Sun?"
- Claude gets the full star data as context and answers with real physics

### 3. Observation Journal
- Every star detail sheet view auto-logs to the journal (or user can explicitly "Save to Journal")
- Each log entry stores:
  - Star name + catalog ID
  - Timestamp + location (city/coords)
  - Estimated sky conditions (derived from time + location, or user-entered)
  - Which tabs they viewed / what they learned
  - Optional freeform note
- Journal home: scrollable list of sessions, grouped by date
- Session view: all objects logged that night, tap to re-open full physics detail
- Stats: total objects logged, spectral class breakdown, most-observed constellations

---

## Data Pipeline

### HYG Star Database
- Download: https://github.com/astronexus/HYG-Database
- Fields you care about: `ra`, `dec`, `mag`, `spect`, `dist`, `absmag`, `lum`, `bf` (Bayer-Flamsteed name)
- On first launch: parse CSV → insert into SQLite via GRDB or SwiftData
- Build a KD-tree (or use SQLite spatial index) over RA/Dec for fast cone queries

### Sky Alignment (hardest part)
The core technical challenge. Pipeline:
1. **CoreLocation** → lat/lon + altitude
2. **CoreMotion** → device attitude (pitch/roll/yaw in world frame)
3. **Date/Time** → compute Local Sidereal Time (LST)
4. **Coordinate transform** → device orientation → azimuth/altitude → RA/Dec
5. **Query KD-tree** → "what stars are within 15° of this RA/Dec?"
6. **Project back** → star's RA/Dec → screen pixel coordinates via inverse transform

Reference: how Sky Guide and Stellarium handle this. Watch out for compass magnetic declination correction — it's a common bug source.

### Stellarium API (optional fallback)
For planets + real-time ephemeris: `https://api.stellarium-web.org/api/objects/info`

---

## UI/UX Direction

**Aesthetic:** Deep space dark theme. Near-black background (#0A0A0F), stars rendered with glow. Typography: monospaced for data values (SF Mono), clean sans-serif for labels (SF Pro). Accent color: electric blue (#4A9EFF) for interactive elements, spectral class colors for star dots.

**Key UX principles:**
- Overlay must be legible at night — never white backgrounds in AR view
- Star labels only appear for bright stars (mag < 3.0) by default to avoid clutter; tap to reveal more
- Bottom sheet physics content should feel like a real reference tool, not a Wikipedia card
- Journal should feel like an actual logbook — sparse, chronological, tactile

---

## Build Phases

### Phase 1 — AR Skeleton
- ARKit camera view running
- HYG database loaded into SQLite
- Sky alignment engine working (even roughly)
- Stars visible as dots on screen in correct positions
- Tap → shows star name only

### Phase 2 — Physics Layer
- Full star detail sheet with Overview + Physics tabs
- Custom HR diagram renderer
- Lifecycle visualization
- Spectral class color system

### Phase 3 — Journal
- SwiftData observation model
- Auto-log on star tap
- Journal list + session view
- Manual notes

### Phase 4 — Spectra + AI
- Absorption line visualization
- Claude API integration for Q&A
- Sky conditions estimation

### Phase 5 — Polish
- Constellation overlays
- Planet markers
- Onboarding / calibration flow
- Performance optimization (60fps AR overlay)

---

## Key Technical Challenges

1. **Sky alignment accuracy** — sensor fusion drift and magnetic compass interference are real. Build a manual calibration step (point at a known bright star to recalibrate) as a fallback.
2. **KD-tree cone queries** — naive SQL `WHERE ra BETWEEN x AND y` is wrong at RA=0/24h boundary. Handle the wraparound.
3. **HR diagram log-log scale** — temperature runs right-to-left (hot left, cool right). Luminosity is log scale (10⁻⁴ to 10⁶ L☉). Get the axes right first before rendering anything else.
4. **Night mode legibility** — AR overlay text needs stroke/shadow to be readable against bright stars and dark sky both.
5. **Battery + thermal** — continuous camera + sensor fusion + GPU overlay is expensive. Profile early, throttle sensor update rates where possible.

---

## Useful References

- HYG Database: https://github.com/astronexus/HYG-Database
- ARKit docs: https://developer.apple.com/documentation/arkit
- Astronomical coordinate transforms: Jean Meeus, *Astronomical Algorithms* (the standard reference)
- Stellarium source (open source) — good reference for sky alignment math
- GRDB.swift — best SQLite wrapper for Swift if you go that route
