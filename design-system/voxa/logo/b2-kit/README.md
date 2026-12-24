# Voxa — B2 basic kit

Selected direction: **B2 — Meter V (two thicker pairs)**.
Approved icon treatment: **aqua background `#17E9C4` + graphite symbol `#141312`**.
Splash keeps **dark background + aqua symbol** (separate from launcher icon).

## What is included

### Android adaptive icon (safe-zone checked)
- `android-adaptive-foreground.svg` — foreground layer (108×108dp canvas), graphite `#141312` mark on transparent.
- `android-adaptive-background.svg` — background layer (108×108dp), solid aqua `#17E9C4`.
- `android-adaptive-monochrome.svg` — monochrome layer for Android 13+ themed icons, single-color `#000000` on transparent.
- Previews: `android-adaptive-full-preview.svg/.png` (approved: aqua bg + graphite mark), `android-adaptive-full-preview-dark.svg/.png` (dark bg + aqua mark, splash context).
- Safe-zone proofs: `android-adaptive-safezone-proof.svg/.png`, `android-adaptive-monochrome-safezone-proof.svg/.png` (dashed circle = 66dp safe zone).

**Safe zone:** symbol is centered and scaled to radius 29.7dp inside the 66dp-diameter (33dp radius) adaptive safe zone (108×108dp canvas). Confirmed by calculation and by the safe-zone proof render.

### Notification icon
- `notification-icon.svg` — white `#FFFFFF` on transparent, 24×24dp canvas, B2 silhouette (two gaps remain readable).
- PNGs: `png/notification-24.png`, `png/notification-48.png`, `png/notification-96.png`.
- Preview: `notification-preview.svg/.png`.

### Lockups (horizontal + stacked, light + dark)
"Dark" = for use on dark backgrounds (aqua mark + bone wordmark). "Light" = for use on light backgrounds (graphite mark + dark wordmark). Transparent SVGs + preview SVGs/PNGs with background.

- Horizontal: `lockup-horizontal-dark.svg`, `lockup-horizontal-light.svg` (+ `-preview` versions).
- Stacked: `lockup-stacked-dark.svg`, `lockup-stacked-light.svg` (+ `-preview` versions).

## Colors
- Aqua: `#17E9C4`
- Graphite: `#141312`
- Bone: `#EDE7DC`
- Paper/light bg: `#F7F4EE`
- Ink: `#1F1B16`

## Notes / verification
- Wordmark "Voxa" is outlined from `assets/fonts/IBMPlexSansArabic-SemiBold.ttf` (OFL). No live text in SVGs.
- No gradients, filters, masks, or embedded rasters.
- `svg_audit.py`: `symbol-b2.svg` 100/100. Adaptive/monochrome/notification score 98/100 with INFO only (intentional safe-zone padding; decimal precision). Lockups score 91/89 with WARNs coming from font-outline curves (near-miss angles) — expected for outlined type, not mark geometry.
- Visual renders were produced with `render_png.py` (Chrome). This environment cannot display images inline to the model; the PNG/SVG files are the review artifacts.
- Not included (not requested): favicon package, full app-icon density set, store graphics, guidelines PDF, app integration.
