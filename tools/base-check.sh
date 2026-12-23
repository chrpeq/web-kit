#!/usr/bin/env bash
# Base-stylesheet gate for the web kit.
#
# base.css owns every non-colour design value and must name no colour. This gate
# enforces three rules on it, plus one on the page skeletons:
#
#   1. Component and layout rules carry no un-named design value. A length or a
#      duration written into a rule instead of read from a token is a value that
#      no theme, density or audit can see.
#   2. Every rule that paints a solid intent background (`background-color:` or
#      the `background:` shorthand) also sets that intent's -on foreground. A
#      solid intent token is a FILL; used alone as a mark it fails 3:1 non-text
#      contrast in dark mode.
#   3. The base carries no colour literal: no hex, no rgb(), hsl(), oklch() or
#      other colour function, and no CSS named colour (`white`, `rebeccapurple`
#      ...) in any declaration value. `transparent` and `currentColor` are
#      allowed: neither names a chosen colour.
#   4. Page skeletons carry no inline style and no <style> block, so every page
#      look comes from base.css plus one theme.
#
# Exemptions to rule 1, both structural rather than stylistic:
#   - @container / @media conditions. CSS does not permit var() in a media or
#     container query condition, so a breakpoint literal there is unavoidable.
#     The matching token is defined beside it for documentation.
#   - 0, 1px and 2px hairlines, percentages and unitless numbers.
#
# Usage:
#   base-check.sh [--base FILE] [--pages DIR]
#     --base FILE   stylesheet to check   (default: kit/base.css beside tools/)
#     --pages DIR   directory of page-*.html skeletons (default: kit/)
#
# Exit 0 = all rules hold. Exit 1 = a violation (printed). Exit 2 = usage error
# or no page-*.html skeleton found.

set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
base="$here/../kit/base.css"
pages="$here/../kit"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --base)  [[ $# -ge 2 ]] || { echo "base-check: --base needs a file" >&2; exit 2; }
             base=$2; shift 2 ;;
    --pages) [[ $# -ge 2 ]] || { echo "base-check: --pages needs a directory" >&2; exit 2; }
             pages=$2; shift 2 ;;
    -h|--help) sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "base-check: unknown argument $1" >&2; exit 2 ;;
  esac
done
[[ -r "$base" ]] || { echo "base-check: cannot read $base" >&2; exit 2; }

rc=0
# Every CSS length and time unit, including viewport, dynamic-viewport and
# container-query units: a unit missing from this list is a bypass.
UNITS='px|rem|em|ex|ch|cap|ic|lh|rlh|vh|vw|vi|vb|vmin|vmax|svh|svw|svi|svb|lvh|lvw|lvi|lvb|dvh|dvw|dvi|dvb|cqw|cqh|cqi|cqb|cqmin|cqmax|pt|pc|cm|mm|in|q|ms|s'

body=$(awk '/@layer (component|layout)/,0' "$base" | perl -0pe 's{/\*.*?\*/}{}gs')
offenders=$(printf '%s\n' "$body" \
  | grep -vE '@container|@media' \
  | grep -oiE "[0-9]+(\.[0-9]+)?($UNITS)\b" \
  | grep -vE '^(0|1px|2px)$' \
  | sort -u || true)
if [[ -n "$offenders" ]]; then
  echo "  FAIL un-named design values in component/layout rules:"
  printf '%s\n' "$offenders" | sed 's/^/    /'
  echo "  Add a component-tier token in the token layer and reference it."
  rc=1
else
  echo "  ok   no un-named design value in component or layout rules"
fi

solids=$(perl -0ne 'while (/\{([^}]*)\}/g) { my $b=$1;
    while ($b =~ /background(?:-color)?:\s*var\(--color-(cta|accent|success|warning|danger|info)\)/g) {
      my $i=$1; print "$i\n" unless $b =~ /(?<![-\w])color:\s*var\(--color-$i-on\)/; } }' "$base" | sort -u || true)
if [[ -n "$solids" ]]; then
  echo "  FAIL solid intent fill used without its -on foreground:"
  printf '%s\n' "$solids" | sed 's/^/    --color-/'
  echo "  A solid is a fill. For a mark, use the -text grade."
  rc=1
else
  echo "  ok   every solid intent fill carries its own -on foreground"
fi

stripped=$(perl -0pe 's{/\*.*?\*/}{}gs' "$base")
colours=$(printf '%s\n' "$stripped" \
  | grep -oE '#[0-9a-fA-F]{3,8}\b|\b(oklch|oklab|lab|lch|hwb|color|rgba?|hsla?)\(' | sort -u || true)
# CSS named colours (CSS Color Level 4, all 148). Every `property: value;`
# declaration is scanned after var() and url() are removed, so a token NAME such
# as --color-snow cannot trip it; only a bare word in a value can.
NAMED='aliceblue antiquewhite aqua aquamarine azure beige bisque black blanchedalmond blue blueviolet brown burlywood cadetblue chartreuse chocolate coral cornflowerblue cornsilk crimson cyan darkblue darkcyan darkgoldenrod darkgray darkgreen darkgrey darkkhaki darkmagenta darkolivegreen darkorange darkorchid darkred darksalmon darkseagreen darkslateblue darkslategray darkslategrey darkturquoise darkviolet deeppink deepskyblue dimgray dimgrey dodgerblue firebrick floralwhite forestgreen fuchsia gainsboro ghostwhite gold goldenrod gray green greenyellow grey honeydew hotpink indianred indigo ivory khaki lavender lavenderblush lawngreen lemonchiffon lightblue lightcoral lightcyan lightgoldenrodyellow lightgray lightgreen lightgrey lightpink lightsalmon lightseagreen lightskyblue lightslategray lightslategrey lightsteelblue lightyellow lime limegreen linen magenta maroon mediumaquamarine mediumblue mediumorchid mediumpurple mediumseagreen mediumslateblue mediumspringgreen mediumturquoise mediumvioletred midnightblue mintcream mistyrose moccasin navajowhite navy oldlace olive olivedrab orange orangered orchid palegoldenrod palegreen paleturquoise palevioletred papayawhip peachpuff peru pink plum powderblue purple rebeccapurple red rosybrown royalblue saddlebrown salmon sandybrown seagreen seashell sienna silver skyblue slateblue slategray slategrey snow springgreen steelblue tan teal thistle tomato turquoise violet wheat white whitesmoke yellow yellowgreen'
named=$(printf '%s\n' "$stripped" | NAMED="$NAMED" perl -0ne '
    my %named = map { $_ => 1 } split / /, $ENV{NAMED};
    while (/([-\w]+)\s*:\s*([^;{}]*);/g) {
      my ($prop, $v) = ($1, $2);
      $v =~ s/\b(?:var|url)\([^)]*\)//g;
      for my $w ($v =~ /[A-Za-z]+/g) { print "$prop: ", lc($w), "\n" if $named{lc $w}; }
    }' | sort -u || true)
if [[ -n "$colours$named" ]]; then
  echo "  FAIL colour literal in the base stylesheet:"
  [[ -n "$colours" ]] && printf '%s\n' "$colours" | sed 's/^/    /'
  [[ -n "$named" ]] && printf '%s\n' "$named" | sed 's/^/    named colour  /'
  rc=1
else
  echo "  ok   no colour literal in the base stylesheet"
fi

shopt -s nullglob
skeletons=("$pages"/page-*.html)
shopt -u nullglob
if [[ ${#skeletons[@]} -eq 0 ]]; then
  echo "base-check: no page-*.html skeletons found in $pages" >&2
  exit 2
else
  # -i: HTML attribute and tag names are case-insensitive (`<main STYLE=...>`).
  styled=$(grep -liE '<style[[:space:]>]|[[:space:]]style=' "${skeletons[@]}" || true)
  if [[ -n "$styled" ]]; then
    echo "  FAIL page skeleton carries its own styling (inline style or <style> block):"
    printf '%s\n' "$styled" | sed 's/^/    /'
    rc=1
  else
    echo "  ok   ${#skeletons[@]} page skeletons carry no inline style or <style> block"
  fi
fi

exit $rc
