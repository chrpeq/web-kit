# web-kit

A design-token kit for dark-first web pages: fifteen OKLCH colour themes generated from three hues each, one theme-independent base stylesheet, six page skeletons that render with no build step, and four gates that prove a theme is colour and only colour and that every token pair a page uses clears WCAG 2.2 contrast.

Repository: `https://github.com/chrpeq/web-kit`. The companion page `https://rpeq.com.au/ai-system/dark-theme` carries the downloadable archive of this repository.

## The problem

Starting a web page means answering the same two questions every time — what should it look like, and will it stay readable — and both answers decay. Hand-picked hex palettes drift between pages; a "theme" that also nudges a padding or a font quietly moves layout when it is swapped; and contrast is checked page by page, if at all, so one dark-mode link at 2:1 survives until someone squints at it.

This kit answers both questions once, at the token level, and makes the answers mechanical. Starting a page is two choices: one theme file and one page skeleton. It was built to give every web interface the author builds one consistent, dark, accessible look.

## What is different

The common alternatives are Open Props, Radix Colors, shadcn/ui theme presets and Tailwind's colour palettes. They supply good colours and tokens; this kit differs in three places, and the gates are the difference rather than the palette:

- **A theme is colour and only colour, enforced.** `tools/theme-check.sh` is an allow-list: every line of a theme file must be a comment, the layer wrapper, a root selector, `color-scheme`, or a colour token whose value parses as a closed colour expression. A theme that sets `padding`, `border`, a non-colour custom property, a hex colour or a length in a colour token fails, and every theme must define the identical 114-token set. Swapping a theme therefore cannot move layout.
- **Whole theme families from three hues.** `tools/generate-theme.py` writes every theme from a neutral, a primary and a secondary hue in `themes.json`, on fixed OKLCH lightness stops and a fixed chroma curve, with the same semantic mapping. Because the structure is fixed, a contrast pass in one theme is a strong prior for the next, and the gate confirms it.
- **Contrast is proven on the tokens, not the page.** `tools/contrast-check.py` resolves every theme's `light-dark()` mapping and tests 82 required foreground/background pairs per theme per mode — 2,460 pairs across 15 themes and both modes — including links and errors on plain surfaces, each intent's own foreground on its solid fill, hover states, focus rings and non-text marks at 3:1. An unresolvable pair fails rather than being skipped. `tools/gamut-verify.sh` then proves the analytic OKLCH conversion matches the pixels a real browser paints.

What it does not have: a component library, JavaScript behaviour, a published npm package, or a design-tool plug-in. It is a stylesheet kit with a generator and gates.

## How it works

```text
themes.json ──► tools/generate-theme.py ──► kit/theme-*.css   colour only: primitive ramps + semantic tier
                                            kit/base.css       everything else: layers, reset, non-colour
                                                               tokens, layout, component anatomy; no colour
                                            kit/page-*.html    skeletons: link base.css + one theme
                                            kit/tailwind.css   optional Tailwind v4 bridge (@theme inline)

check.sh ──► 1 theme-check.sh     allow-list + identical token set
             2 base-check.sh      no un-named length/duration in layout or component rules,
                                  no colour literal (hex, function or named), solid fills carry -on
             3 contrast-check.py  every required pair, every theme, both modes
             4 gamut-verify.sh    analytic OKLCH -> sRGB equals browser-painted pixels
```

**Three token tiers.** Primitive ramps (`--c-neutral-50` … `--c-info-950`, eleven fixed lightness stops) exist only inside theme files. Components read only the semantic tier (`--color-surface`, `--color-text-muted`, `--color-danger-text` …). Component-tier dimensions live in `base.css`.

**Intent quartets, no single inverse.** Each intent — cta, accent, success, warning, danger, info — ships a solid, a `-subtle` tint, a `-text` foreground and its own `-on` foreground for the solid. A single "inverse" text token was measured, when the kit was built, to leave 19 required pairs between 2.4:1 and 4.4:1, because no amber dark enough to carry white text still reads as amber; warning therefore takes dark text and the others light.

**Plain CSS on `:root`, so pages render without a build.** Themes declare custom properties on `:root` inside `@layer token`, not inside Tailwind's `@theme`, which a browser discards. Every skeleton opens straight from disk. The Tailwind entry bridges the same properties with `@theme inline`, so there is one definition per token for both routes.

**Dark first, two states.** Every theme's root `color-scheme` is `dark`; `light-dark()` resolves against it, so a page is dark with `data-theme="dark"` or with no attribute, under any OS preference. Light-mode tokens exist and pass the same gate, and are reached only by an explicit `data-theme="light"`. Nothing reads `prefers-color-scheme`. The rule is written up in [docs/dark-theme.md](docs/dark-theme.md).

**Trade-offs, stated.**

- The theme gate is line-oriented: it expects one declaration per line, as the generator writes. A hand-formatted theme with several declarations on a line fails rather than passing; that is the safe direction, but it is a format constraint.
- The contrast gate clamps out-of-gamut OKLCH per channel. That is only trustworthy because gate 4 compares it with real rendering; without a browser, gate 4 fails rather than passing.
- Breakpoints in `@media` and `@container` conditions are literals, because CSS does not allow `var()` there. The matching tokens are defined beside them for documentation only.
- Tailwind's own spacing steps that the kit does not define (`p-7`) still generate from Tailwind's base; the kit steps take over `p-1` to `p-6` and `p-8` at the same numbers.

The full standard — principles, surface hierarchy, typography, space, layout, cascade layers, motion and the exact contrast pairs — is [docs/web-style.md](docs/web-style.md).

## Install and run

Requirements:

- Gates and tests: `bash`, `perl`, `python3` (standard library only) and a Chromium-family browser for gate 4 and the render test.
- Tailwind route test only: Node.js 22 or later and pnpm (`package.json` declares `engines.node >=22` and `packageManager pnpm@10.28.0`).
- Tested with Python 3.13.5, Google Chrome 147, Node 24.22.3 and pnpm 10.28.0. Browser discovery also looks for Chromium and a Playwright `chrome-headless-shell`, which were not tested.
- Node 20: `pnpm install` prints `WARN Unsupported engine: wanted: {"node":">=22"}` and then installs, and the full suite passed on Node 20.19.6 when recorded on 2026-11-14; Node 20 is outside the declared engine range and is not supported.
- No Node at all: `./test/run.sh --no-tailwind` skips only the Tailwind test and reports the skip.

```sh
git clone https://github.com/chrpeq/web-kit.git   # or unpack the archive from the companion page
cd web-kit
./check.sh                      # the four gates — exit 0 only when all pass
pnpm install --frozen-lockfile  # only for the Tailwind route test
./test/run.sh                   # every gate's pass and failure cases, generator, render, Tailwind
./test/run.sh --no-tailwind     # the same without Node; the skip is counted and reported
```

Nothing is installed outside the repository: `pnpm install` writes `node_modules/` here, and every check writes only to its own temporary directory (or to `--work DIR` when given). There is no hosted CI configuration; `check.sh` and `test/run.sh` are the CI.

### Use it in a page

Plain CSS, no build:

```html
<html lang="en" data-theme="dark">
<link rel="stylesheet" href="base.css">
<link rel="stylesheet" href="theme-slate-emerald.css">   <!-- swap this line, nothing else -->
```

Copy `kit/base.css`, one `kit/theme-*.css` and a skeleton from `kit/page-*.html` (register, record, dashboard, setting, guide, landing). To see them without copying anything, open any `kit/page-*.html` from disk; each one links `base.css` and one theme and renders dark with no server or build. Replace every placeholder label (the people, phone numbers and addresses in the skeletons are synthetic: `Example Person`, `+1 555 01xx`, `example.com`); the skeletons are structure, not behaviour — sorting, filtering, validation timing and focus handling are marked where they belong and are yours to implement.

Tailwind v4: copy `kit/` and import the entry, swapping the theme import inside it.

```css
@import "./kit/tailwind.css";
```

Utilities such as `bg-surface`, `text-text-muted`, `border-border`, `bg-cta` and `dark:*` then generate from the same tokens. Density is one page-level attribute: `<html data-density="compact">`.

### Add a theme

Add an entry to `themes.json` and regenerate:

```json
{ "name": "harbour-coral", "hue_neutral": 220, "hue_cta": 230, "hue_accent": 30,
  "character": "Blue-grey ground, blue primary, coral secondary",
  "use_for": "Example: a consumer tool with a warm accent." }
```

```sh
python3 tools/generate-theme.py --only harbour-coral
./check.sh
```

The test suite generates a theme with these three hues and requires it to pass the invariant and contrast gates (test G6).

## Configuration reference

**Table 1 Command-line options**

| Command | Option | Default | Meaning |
|---|---|---|---|
| `check.sh` | `--kit DIR` | `kit/` | Kit directory to check |
| `check.sh`, `tools/gamut-verify.sh`, `test/run.sh` | `--browser PATH` | discovered | Chromium-family executable |
| `check.sh`, `tools/gamut-verify.sh`, `test/run.sh` | `--work DIR` | private temp dir | Keep probe pages, captures and logs in DIR; never removed |
| `tools/theme-check.sh` | `--kit DIR` or `FILE…` | `kit/theme-*.css` | Theme files to check |
| `tools/base-check.sh` | `--base FILE`, `--pages DIR` | `kit/base.css`, `kit/` | Base stylesheet and skeleton directory |
| `tools/contrast-check.py` | `--kit DIR` or `FILE…` | `kit/theme-*.css` | Theme files to check |
| `tools/generate-theme.py` | `--spec FILE` | `themes.json` | Theme spec |
| `tools/generate-theme.py` | `--out DIR` | `kit/` | Where `theme-<name>.css` files are written |
| `tools/generate-theme.py` | `--only NAME` (repeatable) | all themes | Generate only these |
| `tools/generate-theme.py` | `--check` | off | Write nothing; exit 1 if a file in `--out` differs from the spec, or (without `--only`) if `--out` holds a `theme-*.css` the spec does not name |
| `test/run.sh` | `--no-tailwind` | off | Skip the Tailwind route test (reported as a skip) |

**Table 2 Environment variables**

| Variable | Default | Meaning |
|---|---|---|
| `WEB_KIT_BROWSER` | unset | Browser executable when `--browser` is not given |
| `PLAYWRIGHT_BROWSERS_PATH` | `~/.cache/ms-playwright` | Where browser discovery looks for a Playwright download after `PATH` |

Browser discovery order: `--browser`, `WEB_KIT_BROWSER`, then `chrome-headless-shell`, `chromium`, `chromium-browser`, `google-chrome`, `google-chrome-stable` on `PATH`, then a Playwright download. Every run uses a private browser profile inside its work directory.

**Table 3 `themes.json` fields**

| Field | Required | Meaning |
|---|---|---|
| `name` | yes | Lowercase words joined by `-`; becomes `theme-<name>.css` |
| `hue_neutral`, `hue_cta`, `hue_accent` | yes | OKLCH hues in degrees, `[0, 360)` |
| `character`, `use_for` | yes | One-line descriptions written into the file header |
| `neutral_chroma` | no | `{ "stop": chroma }` overrides of the neutral ramp, chroma `[0, 0.4]` |
| `neutral_lightness` | no | `{ "stop": lightness }` overrides of the neutral ramp, `[0, 1]` |

Exit codes for every tool: 0 pass, 1 a gate or check failed (each violation is printed), 2 usage or spec error.

## Tests

`test/run.sh` runs 33 tests. Each failure case copies the shipped kit, plants one defect, and passes only when the gate exits with the documented code and its output names the defect:

- generator: shipped themes equal the spec's output byte for byte; a hand edit is reported as drift; an out-of-range hue or missing field is refused by name; a new three-hue theme passes the gates; a theme file the spec does not name is reported as stray
- theme invariant: `padding`, `border` (a bypass of an earlier deny-list version), a `--space-4` property, a length in a colour token, a hex colour, a missing token and an empty theme file each fail by name
- base: an un-named `13px`, a `50dvh`, a hex colour, a named colour (`white`), a solid fill without its `-on` foreground through `background-color:` and through the `background:` shorthand, and an inline style in a skeleton each fail
- contrast: `--color-text-muted` edited to 3.68:1 fails with the pair named; a missing token and an alpha-valued token fail as untestable
- gamut: matches the browser in all 30 theme/mode combinations; no browser is a failure
- render: each skeleton, opened from `file://`, paints the theme's dark `--color-bg`; served unchanged and probed live at 320, 500 and 1280 px under a light and a dark OS preference, both stylesheets load, layout applies, ground and text equal the dark tokens, there is no horizontal page scroll, removing `data-theme` stays dark and only `data-theme="light"` turns light; a skeleton with a missing theme file fails
- Tailwind: the built CSS has the kit's layer order, token utilities and the two-state `dark:` variant with no `prefers-color-scheme`; rendered, a utility fill on a bare `<button>` and utility padding on a `.btn` win over the kit's reset and components; a negative control without the layer line reproduces the transparent button
- aggregate: `check.sh` on a kit with one bad theme fails and names that gate

Recorded result, run from a fresh copy of this repository on 2026-11-14 under a clean environment (Debian Linux, Python 3.13.5, perl 5.40.1, Google Chrome 147.0.7727.116, Node 24.22.3, pnpm 10.28.0; `pnpm install --frozen-lockfile` added 31 packages, exit 0):

- `./check.sh` — all four gates pass: 15 themes, 114 colour tokens each, identical token set; 2,460 of 2,460 required pairs tested, 0 untestable, 0 failing; 1,050 tokens cross-checked against browser-painted pixels in 30 theme/mode combinations, worst per-channel difference 1/255. Exit 0.
- `./test/run.sh` — 33 run, 33 passed, 0 failed, 0 skipped. Exit 0.
- `./test/run.sh --no-tailwind` — 32 run, 32 passed, 0 failed, 1 skipped. Exit 0.

After each run the copy's 46 files were byte-identical to the repository; the checks write nothing into the tree.

## Known limitations

- Only Chromium-family browsers are supported for gate 4 and the render test; Firefox and WebKit rendering are not checked. Only Google Chrome 147 was exercised; discovery of Chromium and a Playwright `chrome-headless-shell` is implemented but untested.
- Headless Chromium cannot open a window narrower than 500 px, so the 320 px reflow check loads each skeleton in a 320 px iframe. Chromium reports the colour-scheme preference inside an iframe from the embedding page, so the 320 px records check width and colour, not the OS-preference case; the 500 px and 1280 px records cover that.
- The skeletons carry no behaviour. The register's filters, sort buttons and empty state are inert markup.
- The theme gate is line-oriented (see trade-offs above).
- Light mode is verified token data but no skeleton or check exercises a full light-mode page beyond its ground colour.
- `packageManager` pins pnpm 10.28.0, the version the recorded runs used; a newer pnpm was available at the time and was not tested.
- There is no hosted CI workflow and no published npm package.

## Maintenance

Maintained as the author uses it in his own projects; issues are read; no release cadence and no compatibility promise beyond the tested versions above.

## Authorship and AI role

Specified, directed and accepted by Craig Harris, the author: his recorded decisions set the split between a look standard and a behaviour standard, that the standard adopts the best available approach on merit rather than copying existing applications, the single Tailwind v4 target, the dark-first rule, and acceptance of the ported themes and domain-neutral skeleton content.

The kit, standard, generator and gates were designed and implemented largely by AI coding agents under that direction and his review: Claude Opus 5 (1M) built the kit and gates; an independent Codex review found that the original deny-list theme check could be bypassed by `border`, `box-sizing` and `white-space`, and it was replaced with the allow-list; Claude Fable 5 ported six themes and Claude Fable 5.1 added the fifteenth; Codex agents (including Codex GPT-5 and Codex GPT-6) closed the theme port, wrote the dark-first rule and made later skeleton and table-scroll changes; Claude Opus 5.5 fixed dialog centring. This repository was extracted and prepared for publication by Claude Opus 5.5, which added the colour-expression grammar, the generator's spec file and drift check, the Tailwind layer-order fix and the render and Tailwind tests. The changes made in this repository were verified by the checks above.

## Licence

Code (stylesheets, skeletons, theme spec, generator, gates and tests): MIT — see [LICENSE](LICENSE).
Standard text in `docs/`: CC BY 4.0 — see [LICENSE-docs](LICENSE-docs).

Third-party notices: no third-party code is redistributed in this repository. Tailwind CSS and `@tailwindcss/cli` (MIT) are development dependencies fetched by `pnpm install` from the npm registry for the optional Tailwind route test only; they are not part of the kit.
