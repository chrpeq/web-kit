# Dark-First Rule

Every page, HTML file and graphical interface built on this kit is dark from first paint. This is a rule, not a preference toggle: a project adopting the kit departs from it only by an explicit, recorded project decision.

This text is licensed under CC BY 4.0 (see `LICENSE-docs`). The code it describes is MIT.

## Scope

- Every website, web application, landing page, dashboard, report, standalone HTML file, generated HTML output, prototype, mockup, preview and interactive visualisation.
- The same rule carries to any graphical interface in the same product, whatever the toolkit: the web token values are the palette to reproduce there.

## Required behaviour

1. **Dark from first paint**, including loading, empty and error states. A light OS or browser preference, a missing saved preference, a reset state or a toolkit default must not silently produce a light interface.
2. **Theme the whole surface the application controls**: page background, panel, card, table, form field, menu, dropdown, dialog, tooltip, navigation, chart and visualisation chrome. A dark header around a white content area does not comply.
3. **Readable light foregrounds on dark surfaces**, with clear focus, selection, hover, disabled and status treatments. The kit's contrast gate proves this at the token level for every theme.
4. **Set the theme explicitly at the root, before paint.** Pages carry `<html data-theme="dark">`; the kit's theme files also default the root `color-scheme` to `dark`, so a page without the attribute is still dark. Body and page backgrounds come from `--color-bg`. Tokens and utility variants must agree: the Tailwind `dark:` variant in `kit/tailwind.css` follows the same rule as the tokens.
5. **Do not follow the system theme.** Nothing in the kit reads `prefers-color-scheme`. Light mode exists in every theme as verified token data and is reached only by an explicit `data-theme="light"` on the root, as a deliberate project decision — not as a default and not as an automatic switch.
6. **Reuse the product's existing dark palette and components** where they exist. A brand, a layout or a historical light stylesheet does not override the rule, and a partial conversion that leaves application-controlled white surfaces is not complete.
7. **Content that needs its own colours keeps them.** Photographs, source documents and similar content may keep their original colours; theme the interface around them. A print layout is a separate medium; an on-screen HTML document is not.
8. **Record what cannot be themed.** If an application-controlled component cannot be themed, record the exact limitation and resolve it before claiming compliance. Do not claim control over operating-system chrome the application cannot configure.

## Acceptance

- Inspect the rendered interface, not only its theme attribute or source setting.
- Verify first load and reload under both a light and a dark OS preference; both must be dark.
- Verify representative controls, dialogs, chart surfaces and loading, error and empty states.
- Verify readable text and visible keyboard focus.

`test/render-check.sh` automates the first two points for the kit's own page skeletons: it renders each one under an explicit light and an explicit dark browser preference, checks the painted ground against the theme's dark `--color-bg`, and checks that removing the `data-theme` attribute keeps the page dark.
