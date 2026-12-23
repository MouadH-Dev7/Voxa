# Voxa - Design System (Master)

Source of truth for the Voxa mobile app (Flutter, Arabic-first RTL).
Generated during a UI/UX pass guided by:

- **unslop** by Damir Sokolovsky (@heydamir) - CC BY 4.0 - https://github.com/heydamir/unslop
- **UI UX Pro Max** by Next Level Builder - MIT - https://github.com/nextlevelbuilder/ui-ux-pro-max-skill

Page-specific overrides belong in `design-system/voxa/pages/<page>.md` and win
over this file.

---

## 1. Product & direction

- **Product:** local-first audio and video library and player. Nothing leaves
  the device; no account, no network required.
- **Audience:** people who keep their own media files and want a fast, private
  player in Arabic, English or French.
- **Character:** calm, exact, a little warm.
- **World:** a night listening room / hi-fi rack: warm graphite, thin meters,
  one lamp.
- **Moments (where richness is allowed):**
  1. Now Playing artwork with a live level cue.
  2. The recently played shelf on Home.
  3. Import progress drawn as a thin level meter.
- **Signature:** a flat `V` next to a short waveform, plus tabular mono
  timecodes. Used sparingly, never everywhere.

## 2. Layout principles

- Mobile-first, single column, 16px page gutters (24-32 on tablets).
- Bottom navigation: 4 destinations max (Library, Import, Video, Settings).
- Fixed chrome (nav bar, mini player, pinned sheet actions) must never hide
  scrollable content: reserve bottom insets.
- Sheets: drag handle + a close affordance; primary action pinned at the
  bottom, everything else scrolls.
- At large text scales (>= 1.4) the layout must reflow: cards move their
  trailing content under the title, rows become columns, headers clamp or
  scroll. Never clip text.

## 3. Color tokens (dark, primary design)

Warm graphite ramp, three text roles, one accent.

| Role | Value | Notes |
| --- | --- | --- |
| Page / surface | `#141312` | warm near-black |
| Surface lowest | `#0E0D0C` | |
| Surface low (sheets) | `#191715` | |
| Surface (cards) | `#1E1B18` | |
| Surface high (inputs, raised) | `#282420` | |
| Surface highest | `#322E29` | |
| Hairline / outline variant | `#3B3630` | borders at 6-10% text opacity |
| Outline / muted | `#8C8377` | |
| Text secondary | `#B3AA9C` | captions, meta |
| Text primary | `#EDE7DC` | |
| Accent (brand) | `#17E9C4` | primary action, selection, one figure |
| On accent | `#06231E` | text on the accent |
| Accent tint (quiet) | `#113B36` | selected surfaces |
| Lamp amber (rare) | `#C9A227` | tertiary, only for a real second meaning |
| Success | `#4CC38A` | |
| Error | `#E5484D` | |

Rules:

- Accent covers a few percent of a screen. Never fill a button row with it.
- No hue-to-hue gradients, gradient text, glows or colored shadows.
- Semantic color only where it means something; otherwise neutral.
- Light theme uses a warm paper ramp (`#F7F4EE` background, `#1F1B16` text,
  `#0F6B7E` accessible teal). Screens that still hard-code dark `AppColors`
  constants are a known light-mode limitation; migrate them to
  `Theme.of(context).colorScheme` before claiming full light-mode support.

## 4. Typography

- Interface: **IBM Plex Sans Arabic** (drawn for Arabic; Latin partner IBM Plex
  Sans).
- Figures/meta: **IBM Plex Mono** with `FontFeature.tabularFigures()`.
- Weights: 400 body, 500 labels/titles. 600 only for rare emphasis. Never 700+.
- Scale (Arabic-first line heights):
  - display 28 / 1.30
  - title 22 / 1.35
  - section 18 / 1.40
  - body 16 / 1.65
  - secondary 14 / 1.55
  - caption 13 / 1.50 (never below 13 for Arabic)
- Letter spacing is always 0. No uppercase tracked labels. No italics.

## 5. Spacing, radii, motion

- Spacing on a 4px grid: 4, 8, 12, 16, 20, 24, 32, 40, 48.
- Radii: controls 10, cards 14, sheets/panels 20, tags 4-6, pills only for
  true status chips.
- Nested radius = outer - padding, never below 4.
- Motion: one ease-out curve. 150ms feedback, 220ms menus, 300ms sheets.
  Only color, background, border, opacity and transform. Respect reduced
  motion. One entrance at most, no looping decoration.

## 6. Component rules

- **Buttons:** one primary per region; secondary is a hairline surface or a
  text action. Shared control radius. Labels ellipsize, never overflow.
- **Icon buttons:** always have a tooltip / semantic label, 48dp target.
- **Chips:** a control radius (10), not a pill, unless it is a status tag.
- **Counts and status:** quiet text or a 6px status dot + label, not glowing
  pills.
- **Progress:** 2-4px track, accent fill, no pill ends.
- **Cards:** surface step + hairline, no shadow on dark. No decorative
  sparklines.
- **Lists:** one row height and gap per list; trailing meta is mono and muted.
- **Empty states:** icon, one sentence, one action.
- **Navigation:** quiet; selected = surface step + accent icon/label. Labels
  at 13px for Arabic.

## 7. RTL (Arabic) rules

- `MaterialApp.locale` + Flutter `Directionality` handle the root; use
  `EdgeInsetsDirectional` / `AlignmentDirectional` / `start`/`end` only.
- Mirror directional icons (chevrons, back/forward) with
  `Directionality.of(context)`; never mirror media controls, clocks, check
  marks or the search glass.
- One digit system per screen (Western digits are used throughout Voxa).
- Arabic punctuation: `،` `؛` `؟`; no space before punctuation.
- Isolate mixed Latin/numbers where punctuation could jump (`TextDirection`
  or `bdi`-equivalent).
- Line heights from section 4; no tracking on Arabic.

## 8. Anti-patterns (do not ship)

- Purple/blue gradients, glow orbs, gradient wordmarks, sparkle badges.
- Uppercase tracked labels or marketing taglines in the chrome.
- Emoji as icons.
- Every element a pill, or every card a chart.
- Font sizes below 13 for Arabic, weights above 600.
- Fixed-height rows containing text that can scale.
- Gesture-only actions with no visible affordance.
- Animating width/height/position; looping decorative animations.
- More than one accent per screen; multiple chart hues without meaning.

## 9. Pre-delivery checklist (mobile)

- [x] Tested at 320px width and 2x text scale (see
      `test/responsive_layout_test.dart`, French/Arabic/English).
- [x] No RenderFlex overflow on the audited screens, tabs, sheets and menus.
- [x] Touch targets >= 48dp (Material), icon buttons labeled.
- [x] Contrast of text roles against their surfaces verified by token
      construction (primary `#EDE7DC` on `#141312`).
- [x] RTL layout mirrored with logical properties; directional icons aware.
- [x] SafeArea respected in the shell, sheets and app bars.
- [x] Reduced motion respected (splash, player overlays).
- [ ] Light mode fully migrated from static dark constants (known gap).
- [ ] Screen reader pass on device (TalkBack) - requires hardware.

## 10. Taste principles

Applied from **Taste Skill 2.6** by Leonxlnx (MIT) -
https://github.com/Leonxlnx/taste-skill

- **Opening in three seconds:** each screen's first viewport states the
  subject and the next step. Library: what you have and how to find it.
  Import: paste a link and preview. Settings: what can be changed.
- **One subject dominates:** artwork on Now Playing, the list on Library,
  the input on Import. Chrome stays quiet around it.
- **Group the words:** title + count + search sit together; labels stay next
  to the controls they change.
- **Plain language:** name the action and its object ("بدء التنزيل",
  "معاينة الوسائط"). No slogans, exclamation marks, mixed scripts or invented
  success. State limits next to the action.
- **Use space:** no decorative rules, eyebrows, badges or glow. Icons carry
  one color unless they carry meaning.
- **Verify in place:** check the weakest view at phone width and at 2x text
  scale before delivering; reduced motion goes straight to the result.

