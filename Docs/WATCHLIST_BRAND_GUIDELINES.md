# WATCHLIST Brand Guidelines

Status: approved identity. The standalone icon and in-app wordmark are separate production assets; final device-size verification remains part of QA.

## Brand concept

WATCHLIST is a premium personal collection for movies and TV shows. The identity combines a sculptural metallic organizer with layered content cards. It should evoke curation, discovery and a personal library — not playback controls.

## Brand architecture

- **App icon:** standalone organizer/card symbol; no text or tagline.
- **Primary logo:** standalone symbol paired with the WATCHLIST wordmark.
- **Wordmark:** WATCHLIST with the English tagline **MOVIES • TV SHOWS • MY LIST**.

## Visual system

- Foundation: midnight navy and deep blue-black.
- Primary material: brushed steel and cool silver.
- Secondary light: restrained amber/orange highlights.
- Supporting light: subtle cyan/steel-blue rim lighting.
- Surfaces: layered glass, dimensional metal, soft reflections and controlled depth.

## Non-negotiable direction

- All brand copy is in English.
- No clapperboards, film reels, play triangles or generic streaming symbols.
- Orange must remain an accent; navy and silver dominate.
- The app icon must remain legible at actual iOS home-screen size.
- Keep the source artwork square; do not bake rounded corners into production exports because iOS applies its own icon mask.

## Asset handoff

The editable wordmark source is committed at `Brand/Logo/Watchlist-Wordmark.svg`, and the primary symbol + wordmark lockup at `Brand/Logo/Watchlist-Primary-Lockup.svg`. The production app-icon source is the approved, standalone, text-free 3D image at `App/Assets.xcassets/AppIcon.appiconset/WatchlistAppIcon.PNG`. It contains the metallic folder, three cinematic cards and checklist motif without a wordmark or tagline.

The build script `scripts/render-app-icon.swift` renders that approved PNG to the `AppIcon.png` filename referenced by the existing asset-catalog `Contents.json`. The in-app logo remains a separate asset, `WatchlistLogo.png`; do not combine the wordmark or tagline into the iOS app icon. The SVG at `Brand/AppIcon/Watchlist-AppIcon-Source.svg` is retained as an editable concept source, not the production icon source. CI verifies the generated icon as part of the simulator build; final small-size and physical-device appearance checks remain in the QA gate.
