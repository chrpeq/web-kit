# Web Style Standard

How pages built on this kit **look**: token architecture, OKLCH colour, theming, typography, space, surface, layout and motion. It does not specify interaction, validation or keyboard behaviour; those belong to a separate behaviour standard.

This text is licensed under CC BY 4.0 (see `LICENSE-docs`). The code it describes is MIT.

## Scope

This standard is the source of truth for appearance in **new applications** and for the kit in `kit/`.

It does not govern a new or edited page inside an **existing** application. That page matches the application it lives in: read that application's stylesheet and follow it. Do not import these tokens into an existing application as a one-page experiment; a half-converted application is worse than a consistent old one. Wholesale conversion is separate, planned work.

The boundary is deliberate. Behaviour should be uniform across everything one team builds; look need not be. Brand differs per application, and consistency *within* an application beats consistency across them.

## Dark first

Pages built on this kit render dark from first paint, whatever the operating-system or browser preference. Light-mode token data exists in every theme and passes the same contrast gate, but a page reaches it only through an explicit `data-theme="light"` on the root. The full rule is in [dark-theme.md](dark-theme.md).

## Principles

1. **Tokens, never literals.** No colour, size, radius or duration is written as a raw value in a component. If a value is worth using, it is worth naming. Exactly two colour keywords are exempt — `transparent` and `currentColor` — because neither names a colour: one is the absence of paint, the other defers to the inherited value. Both are immune to a theme swap by construction, which is the property the rule exists to protect.
2. **Semantic names, not descriptive ones.** `--color-danger`, not `--color-red`. The day danger becomes amber, a descriptive name becomes a lie.
3. **Composition over decoration.** Improve a page with structure, grouping, hierarchy and spacing before reaching for colour, borders or effects.
4. **Dense but controlled.** These are working applications. Pages should read as information-rich and serious, never loose, hollow or noisy.
5. **Hierarchy is visible without reading.** Primary content, supporting content, controls and alerts are distinguishable by weight alone.
6. **One border layer.** Use tonal separation before reaching for a second border. Nested bordered boxes are a defect.
7. **A theme changes colour, not layout.** This is structural, not a guideline — see the consistency invariant below.

## Token architecture

Three tiers. Each tier may reference the tier above it and never the tier below.

| Tier | Example | Used in markup? | Changes per theme? |
|---|---|---|---|
| **Primitive** | `--c-neutral-900`, `--c-cta-500` | **Never** | Yes — this is the ramp a theme supplies |
| **Semantic** | `--color-surface`, `--color-text-muted`, `--color-cta` | **Yes — the only tier components touch** | No — the *names* are fixed; only what they resolve to changes |
| **Component** | `--rail-w`, `--dialog-max-w` | Yes, within that component | Rarely, and only via the semantic tier |

The semantic tier is the contract. A component that reads `--color-surface` keeps working under every theme, present and future, because every theme must define the full semantic set. A component that reads a primitive such as `--c-cta-500` is broken the moment a theme's primary is not the colour it assumed.

### The semantic set

Every theme defines all of these. A theme that omits one is incomplete, not minimal.

```text
Surface     --color-bg              page ground
            --color-surface         primary content surface
            --color-surface-raised  elevated: cards, menus, dialogs
            --color-surface-sunken  recessed: wells, code blocks, inset panels
            --color-surface-overlay scrim behind a modal
            --color-shadow          shadow colour (geometry lives in base.css)

Text        --color-text            body and primary content
            --color-text-strong     headings and emphasis
            --color-text-muted      metadata and secondary detail
            (there is deliberately no single "inverse" — see Intent below)

Line        --color-border          default separator
            --color-border-strong   emphasised or focused edge
            --color-ring            focus indicator

Intent      --color-cta             primary call to action
            --color-accent          secondary emphasis
            --color-success
            --color-warning
            --color-danger
            --color-info
            plus -subtle, -text and -on for each
```

Intent colours come as a **quartet**, and each part exists because omitting it produces a measurable failure:

| Part | Role |
|---|---|
| `--color-<intent>` | The solid fill |
| `--color-<intent>-subtle` | Tonal background for strips, badges, selected states |
| `--color-<intent>-text` | Foreground guaranteed to pass on `-subtle` and on every surface |
| `--color-<intent>-on` | Foreground guaranteed to pass on the **solid** |

**There is deliberately no single `--color-text-inverse`.** A near-white foreground clears 4.5:1 on a deep blue, green, red or violet, but no amber dark enough to carry white text still reads as amber — so warning ships a bright solid with **dark** text while every other intent ships a deep solid with light text. A single inverse token forces one of those two cases to fail, and it fails silently because it looks plausible in the other. Measured when the kit was built: with one inverse, 19 of the required pairs sat between 2.4:1 and 4.4:1.

Deriving a foreground at the component level is the other route to the same failure. Read `-on` and `-text`; never compute.

## Colour system

### OKLCH, not HSL or hex

All colour is authored in **OKLCH**. This is not a preference:

- **Lightness is perceptual.** In HSL, `hsl(60 100% 50%)` and `hsl(240 100% 50%)` claim equal lightness and differ enormously to the eye. In OKLCH, equal `L` looks equally light, so a ramp steps evenly and contrast becomes predictable rather than eyeballed.
- **Hue stays put.** Adjusting lightness in OKLCH does not drift the hue, so a ramp reads as one colour family.
- **Wider gamut.** OKLCH addresses P3 on displays that have it, degrading safely where they do not.

Format: `oklch(L C H)` — `L` from 0 to 1, `C` chroma from 0 upward, `H` in degrees.

### Ramp construction

Each theme supplies neutral and accent ramps at fixed lightness stops. Fixing the stops across every theme is what makes a token swap safe.

```text
Stop     50    100   200   300   400   500   600   700   800   900   950
L       0.98  0.95  0.90  0.82  0.72  0.62  0.53  0.44  0.34  0.24  0.16
```

- **Neutrals** hold chroma very low (roughly 0.005–0.03) at the theme's base hue. A neutral with zero chroma is grey; a neutral carrying a trace of the accent hue is what makes a dark interface feel considered rather than flat.
- **Accents** peak in chroma near the 500–600 stops and taper toward both ends, because high chroma cannot be sustained at extreme lightness.
- **Intent hues are shared by every theme** — success 150, warning 75, danger 25, info 235 — so meaning never shifts with brand.
- Do not invent intermediate stops. If a value between 500 and 600 seems needed, the design is relying on a distinction too fine to survive a theme change.

`tools/generate-theme.py` holds these constants and writes every theme from three hues (neutral, primary, secondary) in `themes.json`, with optional per-stop overrides of the neutral ramp where a hue alone cannot reach the intended ground.

## Theming mechanism

Each theme sets the scheme on the root and resolves every semantic token with `light-dark()`:

```css
@layer token {
  :root {
    color-scheme: dark;
    --color-surface: light-dark(var(--c-neutral-50), var(--c-neutral-900));
    --color-text:    light-dark(var(--c-neutral-800), var(--c-neutral-100));
  }
  :root[data-theme="light"] { color-scheme: light; }
  :root[data-theme="dark"]  { color-scheme: dark; }
}
```

`light-dark()` resolves against the used `color-scheme`, so one attribute switches every token at once. This is why the whole palette is defined in one place rather than duplicated across `:root` and a `.dark` block — one definition per token, not two. Because the root scheme is `dark` and no rule reads `prefers-color-scheme`, a page is dark with `data-theme="dark"` or with no attribute at all, under any OS preference.

**Never** define a colour only inside a media query or only inside a `[data-theme]` block. Every token has a base definition; mode variants refine it.

### Tailwind v4 binding

The kit targets Tailwind v4 for utility classes. Themes are authored as plain custom properties on `:root`, and one entry file, `kit/tailwind.css`, bridges them into Tailwind's utility namespace with `@theme inline`:

```css
/* theme-<name>.css — plain CSS, readable by a browser with no build */
@layer token {
  :root {
    color-scheme: dark;
    --color-surface: light-dark(var(--c-neutral-50), var(--c-neutral-900));
  }
}

/* tailwind.css — the entry an application imports */
@layer theme, reset, base, token, layout, component, components, utility, utilities, override;
@import "tailwindcss";
@import "./theme-slate-emerald.css";
@import "./base.css";

@custom-variant dark (&:where(:root:not([data-theme="light"]), :root:not([data-theme="light"]) *));

@theme inline {
  --color-surface: var(--color-surface);
}
```

**Why authored on `:root` rather than inside `@theme`.** `@theme` is a Tailwind at-rule; a browser discards it along with its contents. A theme written that way cannot render without a build, which would make the page skeletons build-dependent and remove the ability to simply open a page and look at it. Authoring on `:root` keeps both routes working from **one** definition per token.

`inline` is what makes this a bridge rather than a duplication: Tailwind emits utilities that reference the `:root` custom property instead of re-declaring it, so the theme file remains the single source. Adding a semantic token means adding it in two places — the theme generator, and this bridge — and the bridge is the only place that list is repeated.

**Why the layer line comes first.** Tailwind declares `theme, base, components, utilities`; without an earlier statement the kit's own layers are appended after Tailwind's, so the kit reset and components outrank every utility (`<button class="bg-cta">` paints nothing, because the reset makes buttons transparent). Declaring the full order first puts the kit reset below Tailwind's preflight, the kit components below Tailwind's, and utilities above both.

**Why the dark variant reads `:not([data-theme="light"])`.** It must match the token layer exactly. Tokens are dark on any root that is not explicitly light, so `dark:` utilities are too. A variant bound only to `[data-theme="dark"]` would leave a root with no attribute with dark tokens and light utilities; one bound to `prefers-color-scheme` would let the OS preference switch utilities while the tokens stay dark.

**What this does not cover:** applications not built on Tailwind v4. The token layer is plain CSS and portable anywhere; the utility conventions are not.

## Theme catalogue

Pick one theme and one page type — two choices, and the page is started.

| Theme | Character | Use for |
|---|---|---|
| **`slate-emerald`** | Cool slate ground, blue primary, emerald secondary | Operational software — dense registers, data grids, long working sessions. **The default; choose this when unsure.** |
| **`navy-violet`** | Deep navy ground, blue primary, violet secondary | Professional-services and authority-facing sites needing more palette range than a single accent |
| **`steel-cyan`** | Near-black steel, blue primary, cold cyan secondary | Technical tools, calculators, instruments where the interface should recede behind the work |
| **`stone-green`** | Warm stone ground, blue primary, green secondary | Marketing and product sites, landing pages — persuasive rather than operational |
| **`graphite-amber`** | Neutral graphite, blue primary, amber secondary | Dashboards and monitoring where warning and attention states carry most of the meaning |
| **`ink-rose`** | Cool ink ground, rose primary, coral secondary | Consumer-facing and editorial surfaces that should not read as enterprise software |
| **`olive-teal`** | Muted olive ground, teal primary, green secondary | Content, documentation and reading-heavy surfaces where blue feels too clinical |
| **`charcoal-blue`** | Pure charcoal, one blue for both primary and secondary | Minimal and monochrome interfaces — one accent, maximum restraint |
| **`night-sky`** | Deep navy ground — visibly blue, not grey — blue primary, emerald secondary | Operational dark work with a navy identity rather than neutral slate |
| **`midnight`** | Achromatic near-black ground, single blue accent | True-black surfaces for OLED displays and a maximum-contrast preference |
| **`ocean`** | Teal-blue ground, cyan primary, teal-green secondary | A rich aquatic dark identity with vivid accents |
| **`forest`** | Dark green ground, green primary, moss secondary | Calm, earthy, focused surfaces. Its primary hue equals the success intent hue by design — the green primary is the identity |
| **`warm-paper`** | Warm cream ground and warm borders, blue primary, amber secondary | A reading-friendly warm identity; its warm neutrals carry into the dark mode |
| **`sky-blue`** | Cool white ground, vivid blue primary, cyan secondary | A professional and airy identity with a vivid blue primary |
| **`navy-gold`** | Deep navy ground, blue primary, gold secondary | Professional-services sites that want a warm metallic accent against a navy ground |

The "ground" descriptions name each theme's neutral hue as it reads in light mode; in the default dark mode each theme's ground is that same hue at stop 950. Five themes — `night-sky`, `midnight`, `ocean`, `forest` and `warm-paper` — override the neutral ramp's chroma or lightness at some stops where a hue alone could not reach the intended ground (see `themes.json`).

Adding a theme means adding an entry to `themes.json`, regenerating, and passing every gate. Nothing else may be added.

## Typography

Five levels. Every text element maps to one.

| Level | Role | Token |
|---|---|---|
| **T1** | Page and section titles | `--text-lg` / `--weight-semibold` |
| **T2** | Group and category labels, uppercase tags | `--text-xs` / `--weight-semibold` / `--tracking-wide` |
| **T3** | Body, table cells, descriptions, form help | `--text-sm` |
| **T4** | Metadata, timestamps, auxiliary detail | `--text-xs` / `--color-text-muted` |
| **T5** | Micro: stat labels, chips, fine print | `--text-2xs` / `--tracking-widest` |

### Fluid scale

Sizes interpolate with viewport rather than stepping at breakpoints:

```css
--text-sm: clamp(0.8125rem, 0.79rem + 0.12vw, 0.875rem);
--text-lg: clamp(1.0625rem, 1.01rem + 0.28vw, 1.25rem);
```

- Metadata always reads quieter than body.
- No content-area heading exceeds T1 except a deliberate display value, such as a large statistic.
- Uppercase is reserved for T2 and T5, always with tracking. Uppercase without added tracking is a legibility defect.
- Line height is set on the token, not per component: roughly 1.5 for body, 1.25 for headings.
- Never set a font size below `--text-2xs` (about 10px). If content needs to be smaller, there is too much of it.
- Font family is not a theme axis. Changing it changes glyph metrics and therefore layout. The families live in the base token layer as `--font-sans` and `--font-mono`; a page may set them on `:root`, a theme file never may.

## Space and rhythm

One scale, no arbitrary values — **fixed at component level, fluid at layout level.**

```text
Component steps — fixed. Padding, gaps inside a control, cell, chip or card.
--space-1  0.25rem   --space-4  1rem       --space-6  1.5rem
--space-2  0.5rem    --space-5  1.25rem    --space-8  2rem
--space-3  0.75rem

Layout steps — fluid. Page gutter and the gap between major sections.
--space-gutter   clamp(1rem, 0.5rem + 2.5vw, 2.5rem)
--space-section  clamp(1.5rem, 1rem + 2.5vw, 3rem)
```

Component spacing stays fixed on purpose. Interpolating the padding inside a chip or table cell breaks optical alignment against fixed-size icons, borders and control heights, and makes dense operational screens shift unpredictably as the window resizes. Layout spacing is where fluidity pays: a page gutter should tighten on a phone and open up on a wide display.

| Context | Comfortable | Compact |
|---|---|---|
| Page gutter | `--space-gutter` | `--space-gutter` |
| Major section gap | `--space-section` | `--space-section` |
| Card padding | `--space-4` | `--space-3` |
| Group gap inside a card | `--space-3` | `--space-2` |
| Table cell padding | `--space-3` | `--space-2` |
| Control cluster gap | `--space-2` | `--space-2` |

- Density is a **page-level** choice applied through one attribute, `<html data-density="compact">`, never a per-component decision.
- Prohibited: component gaps above `--space-8`, card padding above `--space-6`, and stacked utilities producing more than about 48px of effective gap between adjacent sections.
- When a page feels loose, fix spacing before touching colour, borders or type.
- Use **logical properties** — `padding-inline`, `margin-block`, `border-inline-start`. Physical properties are reserved for genuinely physical cases such as a drop-shadow offset.

## Surface hierarchy

Four layers. Adjacent elements do not carry equal weight without reason.

| Layer | Role | Background | Border |
|---|---|---|---|
| **L1** Primary content | Tables, main forms, dense panels | `--color-surface` | `--color-border`, `--radius-lg` |
| **L2** Supporting | Metadata, side panels, summary cards | `--color-surface-sunken` | Tonal only, or a reduced-emphasis border |
| **L3** Controls | Toolbars, filter rows, action groups | Transparent | None, or a single bottom edge |
| **L4** Signal strips | Stat rows, status and warning strips | An intent `-subtle` fill | None, or one leading accent edge |

- Two L1 surfaces are never directly adjacent without a gap or tonal separation.
- L2 always reads quieter than L1; L3 never competes with content.
- **Maximum one full border in a nested stack.** A table inside a bordered wrapper does not get its own border.
- Elevation is carried by surface token and border, not by heavy shadow. Shadow is reserved for genuinely floating layers — menus, dialogs — and comes from `--shadow-*` tokens.

## Layout and responsiveness

- **Components respond to their container**, using container queries. A card must look right in a main column and in a narrow sidebar without knowing which it is in.
- **Viewport breakpoints govern page layout only** — how many columns the page has, whether a sidebar is present.
- Content reflows to a 320px viewport without horizontal page scroll. Wide data grids scroll within their own container.
- Constrain reading measure to roughly 65–75 characters. Full-bleed body text is a defect.
- Reserve space for content that arrives later so nothing shifts on load.

## Cascade layers

Declare the order once, at the top, before anything else:

```css
@layer reset, base, token, layout, component, utility, override;
```

Because order is declared, a later-defined rule cannot accidentally outrank an earlier layer, and specificity stops being a weapon. `!important` is prohibited outside the `override` layer, and any use there needs a comment explaining what external constraint forced it. The kit's one use is the `prefers-reduced-motion` rule in `base.css`, whose constraint is a page's own unlayered stylesheet outranking every layer.

**Keep an override in the same layer as the rule it overrides.** Layer order beats specificity entirely, so a media or container query sitting in an earlier layer loses to a plain base rule in a later one — and loses *silently*, because the query is syntactically fine and simply never wins. A responsive rule placed in `layout` while its base rule lives in `component` will never apply at any viewport. This is the one way cascade layers can hurt, and it is only visible by rendering at the size that should have triggered the override.

## Component anatomy

Shared anatomy so components stay recognisable across themes.

- **Radius** — `--radius-sm` for controls and chips, `--radius-lg` for cards and dialogs, `--radius-full` for pills and avatars. Do not mix radii within one row.
- **Control height** — a single scale for buttons, inputs and selects so they align on a row without adjustment.
- **Focus** — one ring, from `--color-ring`, applied through `:focus-visible`, never removed, never restyled per component.
- **Status badge** — an intent `-subtle` fill, its `-text` foreground, and an optional matching border. One badge system per application; a second is a defect.
- **Marks** — status dots and chart keys use the `-text` grade, never the solid. A solid is a fill and is only used where its own `-on` foreground sits on it.
- **Disabled** — reduced opacity, never below the point of legibility, and never expressed as a hard-coded grey that breaks in the other mode.

## Motion

- Durations come from tokens: roughly 120ms for a state change, 180ms for a small transition, 260ms for an entrance. Beyond that, motion is being noticed rather than felt.
- Ease out for entrances, ease in for exits.
- Animate `transform`, `opacity` and colour (`background-color`, `border-color`, `color`); never a layout property, which causes reflow.
- Honour `prefers-reduced-motion`: reduce to a near-instant change. Never simply drop the transition and let content jump.

## Contrast gate

Contrast is verified on the **tokens**, not per page, so that any page built from them inherits the pass.

Every theme, in both modes, must clear WCAG 2.2 AA on:

- `--color-text`, `--color-text-strong` and `--color-text-muted` on `--color-bg`, `--color-surface`, `--color-surface-raised` and `--color-surface-sunken` — 4.5:1. Muted is the pair that fails most often, and dropping it to 3:1 because "it is only metadata" is not permitted.
- Each intent `-text` on its matching `-subtle` and on all four surfaces — 4.5:1. Links and field errors put `-text` tokens straight on surfaces.
- Each intent's `-on` against its own solid fill, and `--color-cta-on` against `--color-cta-hover` — 4.5:1.
- Each intent `-text` as a non-text mark on all four surfaces, and `--color-cta-text` as the selected-state edge on `--color-cta-subtle` — 3:1 (WCAG 2.2 SC 1.4.11).
- `--color-border-strong` and `--color-ring` against all four surfaces — 3:1.

That is 82 pairs per theme per mode. A theme that fails any pair is not shipped. Adjust the ramp stop rather than special-casing the component. A required pair that cannot be resolved — a missing token, a malformed value, an alpha value — is a failure, never a skip.

This is not a manual review. Run it:

```sh
python3 tools/contrast-check.py
```

The script resolves each theme's own OKLCH primitives and `light-dark()` mapping, converts to sRGB, and reports every failing pair by name, in each mode. It exits non-zero on any failure. `tools/gamut-verify.sh` separately proves that conversion matches the pixels a browser paints.

Colour is never the sole carrier of meaning — pair it with text, icon or position.

## The consistency invariant

**A theme may change colour. A theme may not change layout.** This is enforced by construction, and it is the acceptance test for the whole kit.

| A theme file may define | A theme file may never define |
|---|---|
| Primitive colour ramps | Any spacing value |
| Semantic colour tokens | Any font family, size, weight or line height |
| Shadow colour | Any radius |
| The root `color-scheme` | Any width, height or grid definition |
| | Any padding, margin or gap |
| | Any breakpoint or container threshold |
| | Any `display`, `position` or `order` |

`tools/theme-check.sh` enforces this as an allow-list: every line of a theme file must be a comment, the `@layer token` wrapper, one of the three root selectors, `color-scheme`, or a `--c-*` / `--color-*` token whose value is a closed colour expression (`oklch()`, `light-dark()`, `var()`, `transparent`, `currentColor`). Anything else fails, and every theme must define an identical token set.

The practical test: every page renders from identical markup and an identical base stylesheet under every theme, with only the theme file swapped. A visual diff shows colour differences and nothing else. If swapping a theme moves a single pixel of layout, the theme file has overreached and the kit has failed.

## Style checklist

- [ ] No raw colour, size, radius or duration literal appears in a component
- [ ] Components read only the semantic tier, never primitives
- [ ] All colour authored in OKLCH
- [ ] The theme defines the complete semantic set, in both modes
- [ ] Every token has a base definition, not only a mode-conditional one
- [ ] Text maps cleanly to T1–T5, and metadata reads quieter than body
- [ ] Spacing comes from the scale — fixed steps at component level, `--space-gutter` / `--space-section` at layout level
- [ ] The page is dark on first paint and reload under both light and dark OS preferences, and tokens and utilities agree
- [ ] Logical properties used throughout
- [ ] No two adjacent L1 surfaces, and no nested double border
- [ ] Components respond to container, not viewport
- [ ] Cascade layer order declared; no `!important` outside `override`
- [ ] Focus ring present, from the token, via `:focus-visible`
- [ ] Motion animates only transform, opacity and colour, and honours reduced motion
- [ ] Every contrast pair in the gate above passes, in both modes
- [ ] The theme file contains no layout-affecting property and no font declaration

The gates prove the tokens; they do not prove a page. Review each rendered page against the checklist.

## Adopting the kit

| Step | Action |
|---|---|
| 1 | Confirm which case applies: **new application** → this standard and the kit. **Existing application** → that application's stylesheet, plus the dark-first rule |
| 2 | Choose a theme and a page type |
| 3 | Copy `base.css` and the chosen theme file; do not author new tokens |
| 4 | Build with semantic tokens only |
| 5 | Fix hierarchy, then spacing, then type — before any colour or border decision |
| 6 | Verify against the checklist above |

### Do not

1. Write a raw colour value in a component
2. Reference a primitive token outside a theme file
3. Add a spacing, size or radius value to a theme file
4. Define a colour only inside a media query or `[data-theme]` block
5. Maintain parallel light and dark blocks where `light-dark()` does the work
6. Use `!important` outside the `override` layer
7. Introduce these tokens into one page of an existing application
