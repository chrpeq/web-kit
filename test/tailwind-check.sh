#!/usr/bin/env bash
# Build the Tailwind v4 route and prove it agrees with the plain-CSS route.
#
# Builds test/fixtures/tailwind/index.html against kit/tailwind.css with the
# pinned Tailwind CLI, checks the emitted CSS, then renders the fixture and
# checks the cascade the browser actually applied:
#   - the layer order puts Tailwind utilities above the kit reset and components
#     (a utility fill on a bare <button>, and utility padding on a .btn, win)
#   - semantic utilities resolve to the theme tokens
#   - `dark:` follows the token layer's two-state model: on with data-theme
#     "dark" or no attribute, off only with "light"; the OS preference is never
#     consulted (no prefers-color-scheme in the output)
# A negative control rebuilds with the layer-order line removed and requires
# the fill check to fail, proving the check can see the defect it guards.
#
# Needs `pnpm install` first (devDependencies: tailwindcss, @tailwindcss/cli).
# Usage: test/tailwind-check.sh [--browser PATH] --work DIR

set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/.." && pwd)
# shellcheck source-path=SCRIPTDIR source=../tools/lib/browser.sh
source "$repo/tools/lib/browser.sh"
browser_arg=""
work=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --browser) [[ $# -ge 2 ]] || { echo "tailwind-check: --browser needs a path" >&2; exit 2; }; browser_arg=$2; shift 2 ;;
    --work)    [[ $# -ge 2 ]] || { echo "tailwind-check: --work needs a directory" >&2; exit 2; }; work=$2; shift 2 ;;
    *) echo "tailwind-check: unknown argument $1" >&2; exit 2 ;;
  esac
done
[[ -n "$work" ]] || { echo "tailwind-check: --work DIR is required" >&2; exit 2; }
mkdir -p "$work" && work=$(cd "$work" && pwd)

cli="$repo/node_modules/.bin/tailwindcss"
[[ -x "$cli" ]] || { echo "  FAIL Tailwind CLI not installed — run: pnpm install"; exit 1; }
BROWSER=$(find_browser "$browser_arg") || { echo "  FAIL no headless browser available"; exit 1; }
mapfile -t FLAGS < <(browser_flags "$work/profile")

fail=0
ok()   { echo "  ok   $*"; }
bad()  { echo "  FAIL $*"; fail=1; }

# build NAME KITDIR — build the fixture against KITDIR/tailwind.css into $work/NAME
build() {
  local dir="$work/$1" kitdir=$2
  mkdir -p "$dir"
  cp "$here/fixtures/tailwind/index.html" "$dir/"
  printf '@import "%s/tailwind.css";\n' "$kitdir" > "$dir/app.css"
  # Automatic source detection scans the working directory: only the fixture.
  (cd "$dir" && "$cli" -i app.css -o out.css) > "$dir/build.log" 2>&1
}

# probe NAME — render $work/NAME/index.html and print its JSON report
probe() {
  "$BROWSER" "${FLAGS[@]}" --virtual-time-budget=2000 --dump-dom "file://$work/$1/index.html" 2>/dev/null \
    | grep -o '<pre id="__probe">[^<]*</pre>' | sed 's|<pre id="__probe">||; s|</pre>||; s|&quot;|"|g'
}

"$cli" --help 2>/dev/null | head -1 | sed 's/^/  cli: /'
if build main "$repo/kit"; then ok "Tailwind build of kit/tailwind.css"; else bad "Tailwind build failed:"; cat "$work/main/build.log"; exit 1; fi
css="$work/main/out.css"

order='@layer theme, reset, base, token, layout, component, components, utility, utilities, override;'
# Tailwind may emit `@layer properties;` first (its @property fallbacks); the
# order that matters is the first statement naming `theme`, which must be ours.
first_layer=$(grep -m1 -E '^@layer theme[a-z, ]*;$' "$css")
if [[ "$first_layer" == "$order" ]]; then ok "layer order: ${first_layer#@layer }"; else bad "first theme-layer statement is '$first_layer'"; fi
for rule in 'bg-cta:background-color: var(--color-cta)' 'text-text-muted:color: var(--color-text-muted)' \
            'border-border:border-color: var(--color-border)' 'p-6:padding: var(--space-6)' \
            'bg-surface:background-color: var(--color-surface)'; do
  cls=${rule%%:*}; decl=${rule#*:}
  if perl -0ne "exit(/\\.\Q$cls\E \\{[^}]*\Q$decl\E/ ? 0 : 1)" "$css"; then ok ".$cls emits $decl"; else bad ".$cls does not emit $decl"; fi
done
# Exact selector string as Tailwind 4.3.5 emits it. A Tailwind release that
# reformats `:where(...)` would fail this line for a cosmetic reason: re-pin and
# update it together. The rendered behaviour is proved separately below
# (modeDark / modeNoAttr / modeLight).
if grep -q 'dark\\:bg-cta:where(:root:not(\[data-theme="light"\]), :root:not(\[data-theme="light"\]) \*)' "$css"; then
  ok "dark: variant bound to :root:not([data-theme=\"light\"])"
else
  bad "dark: variant selector not found in the two-state form"
fi
if grep -q 'prefers-color-scheme' "$css"; then bad "output consults prefers-color-scheme"; else ok "output never consults prefers-color-scheme"; fi

report=$(probe main)
[[ -n "$report" ]] || { bad "fixture render produced no report"; exit 1; }
printf '  render: %s\n' "$report"
REPORT="$report" KIT="$repo/kit" TOOLS="$repo/tools" python3 - <<'PY' || fail=1
import importlib, json, os, sys
sys.dont_write_bytecode = True   # importing the gate must not litter tools/
sys.path.insert(0, os.environ['TOOLS'])
cc = importlib.import_module('contrast-check')
decls = cc.parse_theme(os.path.join(os.environ['KIT'], 'theme-slate-emerald.css'))
def rgb(tok, mode):
    return list(cc.to_srgb8(cc.resolve(tok, decls, mode)))
def near(a, b): return all(abs(x - y) <= 1 for x, y in zip(a[:3], b)) and a[3] == 255
r = json.loads(os.environ['REPORT'])
rem = float(r['remPx'][:-2])
checks = [
    (near(r['fillBg'], rgb('--color-cta', 'dark')), f"bare <button class=bg-cta> paints dark --color-cta {rgb('--color-cta','dark')} (got {r['fillBg']})"),
    (r['padInline'] == f"{1.5 * rem:g}px" and r['padBlock'] == f"{1.5 * rem:g}px", f"p-6 on .btn gives {1.5 * rem:g}px padding (got {r['padInline']} / {r['padBlock']})"),
    (near(r['modeDark'], rgb('--color-cta', 'dark')), "dark:bg-cta applies under data-theme=dark"),
    (near(r['modeNoAttr'], rgb('--color-cta', 'dark')), "dark:bg-cta applies with no data-theme (dark default)"),
    (near(r['modeLight'], rgb('--color-surface', 'light')), "dark:bg-cta is off under data-theme=light; bg-surface is light --color-surface"),
    (near(r['muted'], rgb('--color-text-muted', 'dark')), "text-text-muted resolves to dark --color-text-muted"),
]
bad = 0
for good, msg in checks:
    print(('  ok   ' if good else '  FAIL ') + msg)
    bad += not good
sys.exit(1 if bad else 0)
PY

# Negative control: the same kit without the layer-order line.
neg="$work/no-layer-kit"
mkdir -p "$neg"
cp "$repo"/kit/*.css "$neg/"
# The negative kit's `@import "tailwindcss"` resolves node_modules upward from
# $work/no-layer-kit/, so the work directory gets a symlink to the repository's
# install. It is the only thing written to --work that is not a build output.
ln -sfn "$repo/node_modules" "$work/node_modules"
grep -v '^@layer theme, reset, base' "$repo/kit/tailwind.css" > "$neg/tailwind.css"
if build negative "$neg"; then
  nreport=$(probe negative)
  if [[ "$nreport" == *'"fillBgRaw":"rgba(0, 0, 0, 0)"'* ]]; then
    ok "negative control: without the layer line the bg-cta button is transparent, and the check sees it"
  else
    bad "negative control did not reproduce the transparent fill: $nreport"
  fi
else
  bad "negative control build failed"; cat "$work/negative/build.log"
fi

echo
if [[ $fail -eq 0 ]]; then echo "Tailwind route holds."; else echo "TAILWIND CHECK FAILED"; fi
exit $fail
