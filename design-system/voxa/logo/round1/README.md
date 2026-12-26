# Voxa — Logo Concepts (Round 1)

## Brief (assumptions — fast track)

- **Name:** Voxa (flat `V`, pronounced "vok-sa").
- **What:** local-first, offline audio & video library and player. Nothing leaves the device.
- **Audience:** people who keep their own media files and want a calm, fast, private player in Arabic, English or French.
- **Adjectives:** calm · exact · warm · private · quietly confident.
- **Where it must work:** app icon / favicon (16–24 px), splash screen, Android adaptive icon, light paper, warm graphite, one-colour, reversed.
- **Constraints:** flat (no gradients, shading, shadows, live text or masks); warm graphite + aqua `#17E9C4` + bone `#EDE7DC`; Arabic-first RTL interface; keep the existing IBM Plex Sans Arabic / IBM Plex Mono typography family (both OFL).
- **Competition / category clichés to avoid:** play triangle in a circle, headphones, music notes, neon purple/blue gradients, a generic V with glossy waveform bars (the old AI JPEG), Spotify-style arcs.

## Concepts

| | Name | Type | One-line idea | Small-size note |
|---|---|---|---|---|
| A | **Lamp V** | Letterform | A 60° flat V with a single solid dot resting in its counter — the one lamp in the Voxa listening room. | Dot is clear at 32 px, softens below 24 px; V still reads at 16 px. |
| B | **Meter V** | Abstract / letterform | A V sliced into three level-meter pairs over a solid base: the flat V and the app's thin meters fused into one mark. | Holds at 16–24 px; gaps blur to a clean V while V stays readable. |
| C | **Signal V** | Combination | A bold tall V beside three rising/falling signal bars: the V-plus-waveform signature of the current splash, tightened and centred. | Bars fade below 24 px; safest evolution, closest to category convention. |

**Recommendation: B — Meter V.** It is the most distinctive at a glance, owns a repeatable construction (horizontal cuts at exact 10 / 13 px gaps), and gives the app icon a memorable silhouette while staying a clear V. Colour hint: aqua `#17E9C4` on warm graphite `#141312` (see `color-hint-b.png`).

## Addendum — app-icon preview (B1 vs B2)

- `voxa-concept-b2-meter-v.svg` — B with **two thicker pairs**: bands 30–74 and 88–132 (44-unit bands, 14-unit gaps), solid base 146–224. Audit: 100/100, no warnings.
- `app-icon-preview.png` — 1600 × 1400 preview board:
  - concepts A, B1 (three pairs), B2 (two thicker pairs), C as colour app icons (aqua `#17E9C4` tile, graphite `#141312` mark);
  - each inside a circular (50%) and a rounded-square (23% corner radius) mask;
  - at 48dp shown at 3× (144px per icon) on light `#F7F4EE` and dark `#141312` panels, side by side;
  - plus a 48dp @1× (48px) strip for true-size legibility.

## Files

- `voxa-concept-a-lamp-v.svg`, `voxa-a-lockup.svg` — symbol + horizontal lockup (black master).
- `voxa-concept-b-meter-v.svg`, `voxa-b-lockup.svg`.
- `voxa-concept-c-signal-v.svg`, `voxa-c-lockup.svg`.
- `concepts.png` / `concepts.svg` — greyscale concept overview for review.
- `color-hint-b.png` — optional colour hint for the recommended direction only.

Wordmark in the lockups: IBM Plex Sans Arabic SemiBold outlines (OFL), tight manual kerning, no live text. Symbol geometry: 256 × 256 viewBox, 60° V (concept A/B) with 40 px perpendicular weight; concept C at 22.5° from vertical. All three symbols pass `svg_audit.py` at 100/100 with no warnings after snapping the angles to 30° / 22.5° and rebalancing the margins.

No logo kit assets (variants, favicon, app icons, presentation board, guidelines) are built yet — that waits for the direction you pick.
