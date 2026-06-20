# Star Catalog Data — AstroLens

AstroLens ships with **two** tiers of star data and chooses the best one available
at runtime.

## 1. Curated bright-star fallback (always present)

The app embeds a hand-checked set of the **~120 brightest / best-known named
stars** directly in Swift (`StarData/BrightStarCatalog.swift`,
`HYGDatabase.curatedStars`). Each entry has real, sourced values:

- `ra` (hours, J2000), `dec` (degrees, J2000)
- apparent magnitude, absolute magnitude
- spectral class (parsed by `Shared/SpectralType.swift`)
- distance in light years, and luminosity (L☉) where well known

Sources: HYG v3, Yale Bright Star Catalogue (BSC5), SIMBAD, Wikipedia.

This set is seeded into the on-disk SQLite store on first launch, so the app
shows accurate stars on a phone **immediately**, with no large download and no
network. Temperature / radius / mass are derived from the spectral class at read
time (`StellarDerivation` in `HYGDatabase.swift`).

## 2. Full HYG catalog (~120,000 stars) — optional drop-in

We do not ship the full ~30–40 MB CSV in the repo. To enable the complete
catalog:

1. Download `hygdata_v3.csv` from the HYG Database project:
   <https://github.com/astronexus/HYG-Database>
   (file: `hygdata_v3.csv`, CSV, ~32 MB).
2. Drop it into this `Resources/` folder and add it to the app target's
   **"Copy Bundle Resources"** build phase in Xcode so it lands in the app
   bundle.
3. Launch the app. On first run after adding the file, `SkyQueryEngine`
   imports it **in the background** (streaming, line-by-line — it never loads the
   whole file into memory and never blocks the main thread). The curated set
   serves queries until the import finishes; afterwards the same SQLite table
   holds all ~120k stars. The import runs only once (guarded by a `meta` flag).

Because curated rows use the same HYG `id`s as the real catalog, the import uses
`INSERT OR IGNORE` and the two tiers merge cleanly.

## Column mapping (HYG v3 → `stars` table)

| HYG column | DB column | Notes                                  |
|------------|-----------|----------------------------------------|
| `id`       | `id`      | primary key (Sol/id 0 skipped)         |
| `proper`   | `name`    | common name, often empty               |
| `bf`       | `bf`      | Bayer/Flamsteed designation            |
| (from `bf`)| `con`     | constellation abbrev (trailing token)  |
| `ra`       | `ra`      | hours, 0..24                           |
| `dec`      | `dec`     | degrees, -90..90                       |
| `mag`      | `mag`     | apparent V                             |
| `absmag`   | `absmag`  | absolute V                             |
| `spect`    | `spect`   | spectral class string                  |
| `dist`     | `dist`    | parsecs (converted to ly on read)      |
| `lum`      | `lum`     | luminosity in L☉                       |

Indexes on `ra` and `dec` back the cone-query box prefilter; see
`SkyQueryEngine.starsInCone` for the wraparound + haversine refinement.
