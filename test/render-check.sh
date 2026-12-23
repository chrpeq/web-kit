#!/usr/bin/env bash
# Render every page skeleton in a headless browser, with no build step, and
# prove it is styled, dark and reflows.
#
# Two routes, because "renders without a build" has two meanings:
#   A. Opened straight from disk (file://): a screenshot's page-ground pixel must
#      equal the theme's dark --color-bg. Nothing but the two linked stylesheets
#      can produce that colour.
#   B. Served unchanged by a plain static server with one measuring script
#      appended (test/probe_server.py), which inspects the live document: both
#      stylesheets parsed, base layout applied, ground and text equal the theme's
#      dark tokens, no horizontal page scroll at 320, 500 and 1280 px (320 inside
#      an iframe, because headless windows stop at 500), and the two-state mode
#      model — removing the data-theme attribute keeps the page dark, and
#      data-theme="light" is the only way to light.
# Route B runs under an explicit light and an explicit dark colour-scheme
# preference. The page must be dark under both.
#
# Usage: test/render-check.sh [--kit DIR] [--browser PATH] --work DIR
# Exit 0 = every skeleton passes every check. Exit 1 = a failure (printed).

set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tools="$here/../tools"
# shellcheck source-path=SCRIPTDIR source=../tools/lib/browser.sh
source "$tools/lib/browser.sh"
kit="$here/../kit"
browser_arg=""
work=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --kit)     [[ $# -ge 2 ]] || { echo "render-check: --kit needs a directory" >&2; exit 2; }; kit=$2; shift 2 ;;
    --browser) [[ $# -ge 2 ]] || { echo "render-check: --browser needs a path" >&2; exit 2; }; browser_arg=$2; shift 2 ;;
    --work)    [[ $# -ge 2 ]] || { echo "render-check: --work needs a directory" >&2; exit 2; }; work=$2; shift 2 ;;
    *) echo "render-check: unknown argument $1" >&2; exit 2 ;;
  esac
done
[[ -n "$work" ]] || { echo "render-check: --work DIR is required" >&2; exit 2; }
kit=$(cd "$kit" && pwd)
mkdir -p "$work" && work=$(cd "$work" && pwd)
BROWSER=$(find_browser "$browser_arg") || { echo "  FAIL no headless browser available"; exit 1; }
mapfile -t FLAGS < <(browser_flags "$work/profile")

shopt -s nullglob
pages=("$kit"/page-*.html)
shopt -u nullglob
[[ ${#pages[@]} -gt 0 ]] || { echo "  FAIL no page-*.html in $kit"; exit 1; }

# --- Route A: straight from disk ------------------------------------------
for p in "${pages[@]}"; do
  n=$(basename "$p" .html)
  "$BROWSER" "${FLAGS[@]}" --window-size=1280,800 --screenshot="$work/file-$n.png" "file://$p" >/dev/null 2>&1
done

# --- Route B: probe over a static server ----------------------------------
PORT=$(start_server "$kit" "$work/.srv" "$here/probe_server.py") || { echo "  FAIL static server did not start"; exit 1; }
trap 'stop_server "$work/.srv"' EXIT

: > "$work/probe.jsonl"
for pref in light dark; do
  # Blink's preferredColorScheme setting: 0 = dark, 1 = light.
  [[ $pref == dark ]] && scheme=0 || scheme=1
  for p in "${pages[@]}"; do
    n=$(basename "$p")
    for w in 320 500 1280; do
      if [[ $w -lt 500 ]]; then
        url="http://127.0.0.1:$PORT/_frame.html?p=$n&w=$w"; win=1280
      else
        url="http://127.0.0.1:$PORT/$n?probe=1"; win=$w
      fi
      "$BROWSER" "${FLAGS[@]}" "--blink-settings=preferredColorScheme=$scheme" --window-size=$win,800 \
        --virtual-time-budget=3000 --dump-dom "$url" 2>/dev/null \
        | grep -o '<pre id="__probe">[^<]*</pre>' | sed 's|<pre id="__probe">||; s|</pre>||; s|&quot;|"|g; s|&amp;|\&|g' \
        | sed "s|^{|{\"pref\":\"$pref\",\"page\":\"$n\",\"vw\":$w,|" >> "$work/probe.jsonl"
    done
  done
done

WORK="$work" KIT="$kit" TOOLS="$tools" N_PAGES=${#pages[@]} python3 "$here/render_verify.py"
