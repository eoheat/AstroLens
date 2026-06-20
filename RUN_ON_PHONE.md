# AstroLens — How to Check It on a Phone

AstroLens is a **native iOS app** (Swift / SwiftUI / ARKit). The core feature —
pointing your phone at the real sky and seeing stars overlaid in the right place —
needs the **camera, gyroscope, accelerometer, and compass of a real iPhone**, plus
Apple's toolchain to build and sign it.

> ⚠️ **The hard requirement: you need a Mac with Xcode to build this.**
> There is no supported way to compile or sideload a native ARKit app onto an
> iPhone purely from Windows. You were on Windows while it was written, so this
> guide covers getting from "source code" to "running on your phone."

---

## 0. What you need

- An **iPhone** (iOS 17 or newer) — a *physical* device, not the Simulator (see §5).
- A **Mac** with **Xcode 15+** installed (free from the Mac App Store).
  - No Mac? See §6 for cloud-Mac options.
- A **free Apple ID** (a paid Developer account is *not* required for personal testing).
- A USB cable (or same Wi-Fi network for wireless debugging).

---

## 1. Get the project onto the Mac

Copy this whole `AstroLens` folder to the Mac (AirDrop, Git, USB, cloud drive — anything).

```bash
# if it's in git:
git clone <your-repo-url> AstroLens
cd AstroLens
```

---

## 2. Generate the Xcode project

The repo ships a `project.yml` (XcodeGen) instead of a committed `.xcodeproj`, so the
project file stays clean and regenerable. On the Mac:

```bash
# install XcodeGen once (Homebrew):
brew install xcodegen

# from the AstroLens folder:
xcodegen generate
```

This produces **`AstroLens.xcodeproj`** and resolves the one Swift Package
dependency (**GRDB**, the SQLite layer) automatically.

```bash
open AstroLens.xcodeproj
```

> No Homebrew/XcodeGen? Alternative: create a new "App" project in Xcode named
> `AstroLens`, delete its starter files, drag the `AstroLens/` source folder in,
> add the **GRDB.swift** package (File ▸ Add Package Dependencies ▸
> `https://github.com/groue/GRDB.swift`), and copy the `NS*UsageDescription` keys
> from `AstroLens/Resources/Info.plist` into the target's Info settings. XcodeGen
> is much less fiddly — prefer it.

---

## 3. Set up signing (one-time)

1. In Xcode, select the **AstroLens** target ▸ **Signing & Capabilities**.
2. Check **Automatically manage signing**.
3. Set **Team** to your Apple ID (Add an Account… if it's not listed).
4. If the bundle id `com.astrolens.AstroLens` is taken, change it to something
   unique like `com.<yourname>.AstroLens`.

---

## 4. Run it on your iPhone

1. Plug the iPhone into the Mac. Tap **Trust** on the phone if prompted.
2. In Xcode's run-destination dropdown (top bar), pick **your iPhone** (not a Simulator).
3. Press **▶ Run** (⌘R). First build takes a minute (it imports the star catalog).
4. First launch on the phone: **Settings ▸ General ▸ VPN & Device Management ▸**
   trust your developer certificate, then reopen the app.
5. Grant **Camera**, **Location**, and **Motion** permissions when asked — the app
   is useless without them.

> Free Apple IDs: the app signature expires after **7 days**. Just re-run from
> Xcode to refresh it.

---

## 5. What to actually check — and why a real device matters

The **Simulator cannot test the main feature.** It has no camera, gyroscope, or
compass, so there are no real stars to align to. The app is built to *not crash* in
the Simulator (you'll get the dark UI and can browse tabs with fixture data), but
**sky alignment only works on a physical iPhone.**

Test these on the phone:

### Sky AR view (the headline feature)
- [ ] Go outside (or near a window) on a **clear night**. Point the phone up.
- [ ] You should see **glowing star dots over the camera feed**, colored by type
      (blue = hot O/B, red-orange = cool M), sized by brightness.
- [ ] Bright stars (Sirius, Vega, Betelgeuse…) show **labels**.
- [ ] As you move the phone, the overlay **tracks the sky** smoothly.
- [ ] **Calibration:** the compass drifts indoors and near metal. Use the
      calibrate button → tap the brightest star you can identify to null the offset.
- [ ] **Tap a star** → the detail sheet slides up.

> Daytime / cloudy / indoors? Alignment still runs — point at where a known star
> *should* be (use any planetarium app as ground truth) and verify the dot lands
> there after calibration. The dots are computed from real ephemeris, not the
> camera, so you don't need to actually *see* the star.

### Star detail sheet (works anywhere, even Simulator)
- [ ] **Overview** — name, Bayer designation, distance (ly + pc), magnitude,
      spectral badge.
- [ ] **Physics** — temperature / luminosity / radius / mass, then the **HR
      diagram** (hot stars on the LEFT, the tapped star's dot animates into place),
      then the **lifecycle** timeline with the current stage highlighted.
- [ ] **Spectra** — visible-spectrum band with **absorption lines labeled by
      element** (H, He, Ca, Na, TiO…), matching the star's class.
- [ ] **Ask** — type a question ("Why is this star bigger than the Sun?"). Without
      an API key it streams a **canned, star-aware** answer (see §7 for real answers).

### Journal
- [ ] Opening any star auto-logs it. Switch to the **Journal** tab.
- [ ] Entries are **grouped by date**, with location/sky-conditions on the session.
- [ ] **Stats** show total logged, spectral-class breakdown, top constellations.
- [ ] Tap an entry → **re-open its full physics detail**.

---

## 6. No Mac? Cloud / borrowed options

- **Cloud Mac:** [MacStadium](https://www.macstadium.com/),
  [MacinCloud](https://www.macincloud.com/), or AWS EC2 Mac instances. Rent by the
  hour, screen-share in, follow §1–§5. You still need to physically attach an
  iPhone — these are best if you primarily want to confirm it **builds**; for true
  AR testing you need a Mac you can plug a phone into.
- **GitHub Actions (macOS runner):** can compile and run the **build + unit checks**
  in CI to confirm the code is sound, but it cannot drive a physical phone or AR.
  Good for "does it compile?" confidence without owning a Mac.
- **Borrow a Mac** for 30 minutes — §2–§4 is all you need; the app and your Apple
  ID travel on the phone afterward (for the 7-day signing window).

---

## 7. Optional: enable the real "Ask" tab (Claude API)

The Ask tab streams real, physics-grounded answers via the Claude API
(`claude-sonnet-4-6`). Without a key it falls back to a canned response — no crash.
To enable real answers, provide an Anthropic API key by **any** of:

- **Keychain (best):** call `ClaudeClient().storeAPIKey("sk-ant-...")` once (e.g. a
  temporary button in the UI), or
- **Environment variable:** set `ANTHROPIC_API_KEY` in the Xcode scheme
  (Product ▸ Scheme ▸ Edit Scheme ▸ Run ▸ Arguments ▸ Environment Variables), or
- **Info.plist (dev only):** add a `ClaudeAPIKey` string entry.

The key is **never hardcoded in the repo.** Get one at <https://console.anthropic.com/>.

---

## 8. Optional: load the full 120k-star catalog

Out of the box the app ships **126 curated bright stars** so it works immediately
without a large download. For the full catalog:

1. Download `hygdata_v3.csv` from
   <https://github.com/astronexus/HYG-Database>.
2. Drop it into `AstroLens/Resources/`.
3. Re-run `xcodegen generate` (so it's added to the bundle) and rebuild.

On next launch it streams the CSV into SQLite in the background (one-time), then
serves the full catalog. See `AstroLens/Resources/BrightStars.md`.

---

## 9. Quick troubleshooting

| Symptom | Fix |
|---|---|
| "Untrusted Developer" on launch | Settings ▸ General ▸ VPN & Device Management ▸ trust your cert (§4.4) |
| No stars in AR view at night | Grant Location/Motion perms; calibrate (§5); compass needs open sky, away from metal/magnets |
| Stars in the wrong place | Magnetic interference — recalibrate by tapping a known bright star |
| Build fails on GRDB API | The data layer targets GRDB 6/7; if the package resolved to an older major, update the version pin in `project.yml` |
| App expires after a week | Free-signing limit — just re-run from Xcode |
| Want to test UI without going outside | Everything except live AR alignment works on the Simulator with fixture stars |
