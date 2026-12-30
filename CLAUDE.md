# Kyiv Time — worker time zone tracker

Scheduling happens in Kyiv time (Europe/Kyiv). Workers are worldwide. This tool shows Kyiv time against up to 6 other cities, live, with a scrubber to pick a Kyiv time and see everyone's local equivalent. Installable PWA, hosted statically (GitHub Pages or any domain). No backend.

## Stack
- Vanilla TypeScript + Vite. No UI framework.
- `cobe` (MIT) for the globe. Base is the 21st.dev component saved in `globe.txt` (React), ported to a vanilla TS module. It has no built-in demo markers/cities: markers and arcs are props, so we pass only Kyiv + the user's cities. We drop arcs, React and the unused props.
- Keep from it: DPR cap of 2, markers with `id`, labels via cobe's `--cobe-<id>` anchor names and `--cobe-visible-<id>` vars.
- Change in the port: auto-spin only (no drag); start aimed at Ukraine; create the globe once and call `update()` when cities change (the original rebuilds it on every markers change); restyle labels to our design rules; without CSS Anchor Positioning, markers show but badges don't.
- `vite-plugin-pwa` for manifest + service worker (offline, installable).
- Time math: native `Intl.DateTimeFormat` with IANA zones only. No moment/luxon/date-fns-tz.
- Relative `base` in Vite config so it works under a GitHub Pages subpath or a custom domain.

## Product rules
- Kyiv is always present, pinned first, and cannot be removed.
- Max 6 additional cities (`MAX_EXTRA`, and `maxExtra` in `mac/Sources/Settings.swift`). Disable adding at 6 and say why.
- City picker: one search box over a bundled city list (name, country, IANA zone, lat/lon). Show country next to each result.
- **Excluded countries (never in the list, never reachable via URL/localStorage): Russia (RU), Belarus (BY), Iran (IR), North Korea (KP), Afghanistan (AF).** Filter at data build time AND when reading saved/shared state.
- Scrubber: shifts the reference Kyiv time (default = now, live). A "Now" control returns to live. All rows update from that one value.
- Each row: city, country, local time, day offset vs Kyiv (e.g. "+1 day"), UTC offset difference ("−10h"). DST must be correct for the scrubbed date, not just today.
- State persists in localStorage and mirrors into the URL (`?c=lisbon,tokyo`) so a link preloads a worker's zones. Validate and drop unknown or excluded ids.

## Globe (optional "Globe" switch, on by default for first-time visitors, saved + always in the URL as `g=1`/`g=0`)
- Lives in `src/globe.ts`; the whole feature is removable by deleting that file, the switch and `syncGlobe` in `main.ts`.
- Created only while the switch is on and destroyed when it's off (frees WebGL). Renders on demand: draws only while on screen and the tab is visible.
- Starts aimed at Kyiv. Calibrated for cobe 2.0.1: `phi = -lon - 90°`, `theta = lat`.
- Badges never fade, dim or hide, even when their city is on the far side of the globe.
- Kyiv badge is always present (coral, above its marker). Each tracked city adds a badge below its marker, with local time that follows the scrubber.
- Badges use cobe's CSS anchor names; browsers without CSS Anchor Positioning get markers but no badges.
- The globe turns slowly on its own and is NOT touch/mouse controlled (dragging fought page scrolling on phones). `prefers-reduced-motion` keeps it still. It also stops while a planned time is set (Planning mode) and resumes from the same spot on "Back to live".

## Design rules (strict)
- Two colours only: coral (accent) and a neutral. The dark theme is pure grey (washed black `#141414`, no brown tint); the light theme is warm paper and ink. Coral is something like #F26B5B, not default red. Light and dark themes, follows system.
- NO: purple/blue gradients, drop shadows, divider lines between everything, colourful icons, hover animations on static things, card-in-card wrappers, decorative placeholders.
- Separate things with spacing and type scale, not borders or boxes. Few DOM wrappers.
- Motion only where something actually changes (globe rotation, a row entering/leaving). Nothing else moves.
- Changes resolve out of a blur (about 8px to 0, 0.3-0.45s, ease `cubic-bezier(0.4,0,0.2,1)`): rows entering/leaving, the picker, the picked-time strip, and all clocks on the 12-hour flip. Never blur anything under a dragging finger (slider, drag grip). Everything is off for `prefers-reduced-motion`.
- Typography does the work: one good sans, tabular numerals for times.
- Icons: minimal single-colour line glyphs, only where text can't do it.

- Wordmark: `assets/kyivtime-logo.svg` is the source; the page header inlines it with `fill="currentColor"` so it follows light/dark. It is used only as the wordmark, not as an icon.

## Welcome screen (first open)
- `src/tour.ts` + `<dialog id="tour">`: one screen. Name, a one-line description, tabs (Android, iPhone, Computer, Pin tab; preselected from the user agent) with a silent looping clip of how to add it to a home screen or pin it, and one "Got it" button. It slides in from the left, half the screen wide (full width on a phone). No skip, no dots. On phones it opens once for a first-time visitor; on desktop browsers (`hover: hover` and `pointer: fine`) it does not, and a small card ("Install this app" plus one line) beside the "?" shows once instead (dismissed on any click or key, or after 12 s). Seen state is `kyiv-time:tour` in localStorage. It opens again from the "?" button after "Add a city". Hidden when the app is already installed (standalone).
- Clips live in `public/clips/*.mp4` + a `.jpg` poster each (720x960). Light theme, 60 fps, and they loop seamlessly (the last frame flows back into the first, no fade to blank). They are fetched whole and played from a blob, so one download feeds the player and the offline cache; the service worker caches `/clips/` at runtime (CacheFirst), not in the install precache.
- Clips are generated, not hand-recorded, via Playwright with system Chrome. `install-scenes.mjs` draws generic, monochrome mock browsers/OS screens (the app inside is real) and `stage.mjs` adds a camera, finger/pointer, coral ring and caption band. Each clip script lays out every move on one timeline (`B.cam`, `B.tap`, `B.show`, `B.say`, ..., ending in `B.loop()`), then the recorder seeks it frame by frame, so the output is a steady 60 fps whatever the machine. Re-record after a UI change: start `npm run dev`, then `CLIP_ORIGIN=http://localhost:<port> node scripts/clips/run.mjs [name...]`. `playwright-core` is a devDependency for this only.

## Mobile first
Every decision answers: "is this good on a phone?"
- Design at 375px first; scale up.
- Touch targets ≥ 44px. Scrubber is thumb-friendly, bottom-reachable.
- Respect safe-area insets; `viewport-fit=cover`; no horizontal scroll.
- Inputs ≥16px font so iOS doesn't zoom. Picker opens as a bottom sheet on mobile.
- Don't let the globe capture page scroll: use `touch-action` carefully.
- Test installed-PWA mode (standalone), offline, and landscape.

## Code conventions
- Strict TS, small modules: `time.ts` (conversion/format), `cities.ts` (data + exclusion), `state.ts` (store + URL + storage), `globe.ts`, `ui/*`.
- Pure functions for time math; unit-test them with Vitest (DST edges, day offsets, half-hour zones like India/Nepal, exclusion filter).
- Keep dependencies minimal; justify any new one.
- Deploy: GitHub Actions to Pages, `npm run build` → `dist`.

## PWA and deploy
- `vite-plugin-pwa` generates the manifest and service worker (auto-update, precaches the app, Latin fonts and the globe chunk; works offline). Icon source is `assets/logo.svg` (a square K mark with a coral dot; not shipped); `node scripts/build-icons.mjs` renders app, maskable, iOS and favicon PNGs into `public/icons/`.
- The globe chunk is lazy-loaded the first time the switch is turned on.
- GeoNames credit (CC BY 4.0): the in-page info icon (name, email, credit) is currently hidden by the owner's choice (`hidden` on `#info` in `index.html`). The credit is in the README.
- Deploy: `.github/workflows/deploy.yml` publishes `dist/` to GitHub Pages on push to `main`. Any static host works; HTTPS is required for install and offline.

## Mac widget (`mac/`)
- Personal use only, ad-hoc signed, never distributed. Native Swift app in `~/Applications/KyivTime.app`: a transparent desktop-level panel (only the globe and its badges) with no Dock icon, opened at login via `SMAppService`.
- The globe is cobe's shader ported to Metal (compiled at launch). If `src/globe.ts` colours, spin speed or marker sizes change, change `GlobeRenderer.swift`/`GlobeView.swift` too.
- It must stay light: 30 fps while visible, zero frames when fully covered, asleep or locked. It keeps spinning on battery (owner's choice). No background behind the globe. "Quiet Look" (right-click, on by default) swaps coral for low-contrast greys; colours are in `Look`.
- Clicking opens the bundled web app in a `WKWebView` (custom scheme `kyivtime://`), which exists only while that window is open. Cities and 12/24-hour sync by watching the web app's URL query, so keep `?c=&h=` working.
- `mac/build.sh install` builds, installs and restarts it. Run it again after web app changes.

## Commands
- `npm run dev` · `npm run build` · `npm run preview` · `npm test`
- `node scripts/build-cities.mjs <cities15000.txt>` · `node scripts/build-icons.mjs` · `node scripts/build-og.mjs` (link-preview image) · `node scripts/clips/run.mjs [name...]` (dev server running)
