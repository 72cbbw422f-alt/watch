# WATCHLIST Brand Guidelines

Status: approved creative direction, production assets pending final review.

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

The editable English wordmark source is committed at `Brand/Logo/Watchlist-Wordmark.svg`. The primary symbol + wordmark lockup is committed at `Brand/Logo/Watchlist-Primary-Lockup.svg`. A scalable vector construction of the standalone icon is committed at `Brand/AppIcon/Watchlist-AppIcon-Source.svg`. The concept asset kit is delivered separately as `Watchlist-Brand-Kit.zip` and contains a 1024 × 1024 icon concept, an Xcode asset-catalog Contents.json, the SVG wordmark lockup and this design direction.

The generated icon is a concept master, not yet integrated into the Xcode project or verified in a device build. The current asset catalog still needs the actual `AppIcon.png` binary added. Before release, review the icon at small sizes, produce final light/dark logo variants if needed, add the icon binary to `App/Assets.xcassets/AppIcon.appiconset/`, and verify the resulting archive/IPA.
