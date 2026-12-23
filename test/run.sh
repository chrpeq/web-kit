#!/usr/bin/env bash
# Test suite for the web kit: each gate's documented pass and its failure cases,
# the generator, the no-build skeleton render, and the Tailwind route.
#
# Every failure case starts from a copy of the shipped kit with one deliberate
# defect, and passes only when the gate exits with the documented code AND its
# output names the defect. A gate that fails for the wrong reason does not pass.
#
# Usage:
#   test/run.sh [--work DIR] [--browser PATH] [--no-tailwind]
#     --work DIR      keep every copy, log and capture in DIR (created if absent,
#                     never removed). Default: a temporary directory, removed
#                     when every test passes and kept (path printed) otherwise.
#     --browser PATH  Chromium-family executable ($WEB_KIT_BROWSER is honoured)
#     --no-tailwind   skip the Tailwind route (it needs `pnpm install`); the
#                     skip is counted and reported, never silent
#
# Exit 0 = every test passed. Exit 1 = at least one failed.

set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/.." && pwd)
tools="$repo/tools"
work=""
browser_args=()
tailwind=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --work)    [[ $# -ge 2 ]] || { echo "run: --work needs a directory" >&2; exit 2; }; work=$2; shift 2 ;;
    --browser) [[ $# -ge 2 ]] || { echo "run: --browser needs a path" >&2; exit 2; }; browser_args=(--browser "$2"); shift 2 ;;
    --no-tailwind) tailwind=0; shift ;;
    -h|--help) sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "run: unknown argument $1" >&2; exit 2 ;;
  esac
done
remove_on_pass=""
if [[ -n "$work" ]]; then
  mkdir -p "$work" && work=$(cd "$work" && pwd)
else
  work=$(mktemp -d); remove_on_pass=$work
fi
mkdir -p "$work/log" "$work/mut"

passed=0; failed=0; skipped=0; failures=()

# expect ID RC PATTERN CMD... — run CMD; pass when it exits RC and its output
# matches the extended regex PATTERN (empty PATTERN = exit code only).
expect() {
  local id=$1 want=$2 pattern=$3; shift 3
  local log="$work/log/$id.log" rc
  "$@" > "$log" 2>&1; rc=$?
  if [[ $rc -eq $want ]] && { [[ -z "$pattern" ]] || grep -qE -- "$pattern" "$log"; }; then
    passed=$((passed + 1))
    printf '  ok   %-4s exit %d  %s\n' "$id" "$rc" "$(desc "$id")"
    [[ -n "$pattern" ]] && grep -m1 -E -- "$pattern" "$log" | sed 's/^[[:space:]]*/             > /'
  else
    failed=$((failed + 1)); failures+=("$id")
    printf '  FAIL %-4s exit %d (want %d)  %s\n' "$id" "$rc" "$want" "$(desc "$id")"
    [[ -n "$pattern" ]] && printf '             wanted output matching: %s\n' "$pattern"
    tail -5 "$log" | sed 's/^/             | /'
  fi
}
declare -A DESC
desc() { printf '%s' "${DESC[$1]}"; }

# mutate ID — copy the shipped kit to $work/mut/ID and print the copy's path.
mutate() { local d="$work/mut/$1"; mkdir -p "$d"; cp "$repo"/kit/*.css "$repo"/kit/*.html "$d/"; printf '%s' "$d"; }
# edit FILE PERL — apply one perl substitution in place, and fail loudly if it
# changed nothing (a mutation that does not land would make a test vacuous).
edit() {
  local before; before=$(md5sum < "$1")
  perl -0pi -e "$2" "$1"
  [[ $(md5sum < "$1") != "$before" ]] || { echo "  test setup error: mutation '$2' did not change $1" >&2; exit 1; }
}
theme="theme-slate-emerald.css"
# Compound steps are shell functions, not `bash -c` strings, so a --work or
# repository path with a space, quote or `$` cannot break a test.
# cmp_all_themes DIR — every shipped theme is byte-identical to DIR's copy.
cmp_all_themes() { local f; for f in "$repo"/kit/theme-*.css; do cmp "$f" "$1/$(basename "$f")" || return 1; done; }
# gate_pair FILE PEER — FILE passes the invariant gate (with PEER as the token-set
# reference) and the contrast gate.
gate_pair() { bash "$tools/theme-check.sh" "$1" "$2" && python3 "$tools/contrast-check.py" "$1"; }

echo "── generator ──────────────────────────────────────────────────"
DESC[G1]="shipped themes are exactly what themes.json generates"
expect G1 0 '15 theme file\(s\) match the spec' python3 "$tools/generate-theme.py" --check
DESC[G2]="regenerating into an empty directory reproduces every shipped theme byte for byte"
mkdir -p "$work/gen"
python3 "$tools/generate-theme.py" --out "$work/gen" > "$work/log/G2-gen.log" 2>&1
expect G2 0 '' cmp_all_themes "$work/gen"
DESC[G3]="a hand edit to a generated theme is reported as drift"
d=$(mutate G3); edit "$d/$theme" 's/oklch\(0\.98 0\.004 257\)/oklch(0.97 0.004 257)/'
expect G3 1 'DRIFT differs .*theme-slate-emerald\.css' python3 "$tools/generate-theme.py" --out "$d" --check
DESC[G4]="a hue outside [0, 360) is refused with the theme and field named"
printf '{"themes":[{"name":"bad","hue_neutral":400,"hue_cta":1,"hue_accent":2,"character":"x","use_for":"y"}]}' > "$work/mut/G4.json"
expect G4 2 "theme 'bad': hue_neutral must be a number in \[0, 360\)" python3 "$tools/generate-theme.py" --spec "$work/mut/G4.json" --out "$work/mut" --check
DESC[G5]="a spec entry missing a field is refused"
printf '{"themes":[{"name":"bad","hue_neutral":10,"hue_cta":1,"character":"x","use_for":"y"}]}' > "$work/mut/G5.json"
expect G5 2 "theme 'bad': missing field\(s\) hue_accent" python3 "$tools/generate-theme.py" --spec "$work/mut/G5.json" --out "$work/mut" --check
DESC[G6]="a new theme from three hues passes the invariant and contrast gates"
mkdir -p "$work/mut/G6"
printf '{"themes":[{"name":"harbour-coral","hue_neutral":220,"hue_cta":230,"hue_accent":30,"character":"Blue-grey ground, blue primary, coral secondary","use_for":"Example theme generated by the test suite."}]}' > "$work/mut/G6.json"
python3 "$tools/generate-theme.py" --spec "$work/mut/G6.json" --out "$work/mut/G6" > "$work/log/G6-gen.log" 2>&1
expect G6 0 'Contrast gate holds' gate_pair "$work/mut/G6/theme-harbour-coral.css" "$repo/kit/$theme"
DESC[G7]="a theme file in --out that the spec does not name is reported as stray drift"
d=$(mutate G7); cp "$d/$theme" "$d/theme-stray.css"
expect G7 1 'DRIFT stray .*theme-stray\.css' python3 "$tools/generate-theme.py" --out "$d" --check

echo
echo "── theme invariant (allow-list) ───────────────────────────────"
DESC[T1]="every shipped theme is colour-only with an identical token set"
expect T1 0 'ok   all 15 themes define an identical token set' bash "$tools/theme-check.sh"
DESC[T2]="a theme given a non-colour property (padding) fails"
d=$(mutate T2); edit "$d/$theme" 's/(    color-scheme: dark;\n)/$1    padding: 1rem;\n/'
expect T2 1 'FAIL theme-slate-emerald\.css: line not permitted in a theme file -> padding: 1rem;' bash "$tools/theme-check.sh" --kit "$d"
DESC[T3]="a theme given border, a past deny-list bypass, fails"
d=$(mutate T3); edit "$d/$theme" 's/(    color-scheme: dark;\n)/$1    border: 1px solid var(--c-neutral-200);\n/'
expect T3 1 'line not permitted in a theme file -> border: 1px solid' bash "$tools/theme-check.sh" --kit "$d"
DESC[T4]="a theme defining a non-colour custom property (--space-4) fails"
d=$(mutate T4); edit "$d/$theme" 's/(    color-scheme: dark;\n)/$1    --space-4: 2rem;\n/'
expect T4 1 'line not permitted in a theme file -> --space-4: 2rem;' bash "$tools/theme-check.sh" --kit "$d"
DESC[T5]="a colour token holding a length fails the colour grammar"
d=$(mutate T5); edit "$d/$theme" 's/--color-bg:( +)light-dark\([^;]*\);/--color-bg:$1 10dvh;/'
expect T5 1 'value is not a colour expression -> --color-bg: +10dvh;' bash "$tools/theme-check.sh" --kit "$d"
DESC[T6]="a hex colour fails the OKLCH-only rule"
d=$(mutate T6); edit "$d/$theme" 's/--c-neutral-50: oklch\([^)]*\);/--c-neutral-50: #f8fafc;/'
expect T6 1 'non-OKLCH colour -> --c-neutral-50: #f8fafc;' bash "$tools/theme-check.sh" --kit "$d"
DESC[T7]="a theme missing a token fails the identical-token-set rule"
d=$(mutate T7); edit "$d/$theme" 's/ *--color-info-on:[^\n]*\n//'
expect T7 1 'FAIL: theme files do not define an identical token set' bash "$tools/theme-check.sh" --kit "$d"
DESC[T8]="an empty theme file is reported by name, not a silent exit"
d=$(mutate T8); : > "$d/theme-empty.css"
expect T8 1 'FAIL theme-empty\.css: defines no colour token' bash "$tools/theme-check.sh" --kit "$d"

echo
echo "── base stylesheet ────────────────────────────────────────────"
DESC[B1]="base.css and the skeletons pass every base rule"
expect B1 0 'ok   6 page skeletons carry no inline style' bash "$tools/base-check.sh"
DESC[B2]="an un-named length in a component rule fails"
d=$(mutate B2); edit "$d/base.css" 's/(\.card \{\n)/$1    margin-block-end: 13px;\n/'
expect B2 1 '^    13px$' bash "$tools/base-check.sh" --base "$d/base.css" --pages "$d"
DESC[B3]="a dynamic-viewport length (dvh) in a component rule fails"
d=$(mutate B3); edit "$d/base.css" 's/(\.panel \{\n)/$1    max-block-size: 50dvh;\n/'
expect B3 1 '50dvh' bash "$tools/base-check.sh" --base "$d/base.css" --pages "$d"
DESC[B4]="a colour literal in the base fails"
d=$(mutate B4); edit "$d/base.css" 's/(\.card \{\n)/$1    outline-color: #ffffff;\n/'
expect B4 1 'FAIL colour literal in the base stylesheet' bash "$tools/base-check.sh" --base "$d/base.css" --pages "$d"
DESC[B5]="a solid intent fill without its -on foreground fails"
d=$(mutate B5); edit "$d/base.css" 's/\.dot--info    \{ background-color: var\(--color-info-text\); \}/.dot--info    { background-color: var(--color-info); }/'
expect B5 1 'FAIL solid intent fill used without its -on foreground' bash "$tools/base-check.sh" --base "$d/base.css" --pages "$d"
DESC[B6]="a skeleton with an inline style fails"
d=$(mutate B6); edit "$d/page-guide.html" 's/<main id="main" class="page">/<main id="main" class="page" style="padding:3px">/'
expect B6 1 'page-guide\.html' bash "$tools/base-check.sh" --base "$d/base.css" --pages "$d"
DESC[B7]="a CSS named colour (white) in the base fails the colour-literal rule"
d=$(mutate B7); edit "$d/base.css" 's/(\.card \{\n)/$1    outline-color: white;\n/'
expect B7 1 'named colour  outline-color: white' bash "$tools/base-check.sh" --base "$d/base.css" --pages "$d"
DESC[B8]="a solid intent fill through the background: shorthand, without its -on foreground, fails"
d=$(mutate B8); edit "$d/base.css" 's/(\.card \{\n)/$1    background: var(--color-cta);\n/'
expect B8 1 '^    --color-cta$' bash "$tools/base-check.sh" --base "$d/base.css" --pages "$d"

echo
echo "── contrast gate ──────────────────────────────────────────────"
DESC[C1]="every required pair is tested and passes; required = tested, 0 untestable"
expect C1 0 'pairs required: 2460   tested: 2460   untestable: 0' python3 "$tools/contrast-check.py"
DESC[C2]="a token pair edited below 4.5:1 fails, naming the pair"
d=$(mutate C2); edit "$d/$theme" 's/(--color-text-muted: +light-dark\(var\(--c-neutral-600\), )var\(--c-neutral-400\)/${1}var(--c-neutral-600)/'
expect C2 1 '[0-9.]+:1  \(need 4\.5\)  --color-text-muted on --color-bg' python3 "$tools/contrast-check.py" --kit "$d"
DESC[C3]="a required token that is missing is a failure (untestable), not a skip"
d=$(mutate C3); edit "$d/$theme" 's/ *--color-info-on:[^\n]*\n//'
expect C3 1 'cannot resolve --color-info-on  \(--color-info-on on --color-info\)' python3 "$tools/contrast-check.py" --kit "$d"
DESC[C4]="a required token given transparency is untestable and fails"
d=$(mutate C4); edit "$d/$theme" 's/(--color-text: +light-dark\(var\(--c-neutral-800\), )var\(--c-neutral-100\)/${1}oklch(0.95 0.006 257 \/ 0.5)/'
expect C4 1 'CONTRAST GATE FAILED — [0-9]+ required pair\(s\) could not be resolved' python3 "$tools/contrast-check.py" --kit "$d"

echo
echo "── gamut verification ─────────────────────────────────────────"
DESC[V1]="the analytic conversion matches browser-painted pixels in every theme and mode"
expect V1 0 'ok   every expected opaque token compared in all 30 combinations, and all match' bash "$tools/gamut-verify.sh" "${browser_args[@]}" --work "$work/gamut"
DESC[V2]="no browser is a failure, never a pass"
expect V2 1 'FAIL no headless browser available' bash "$tools/gamut-verify.sh" --browser /nonexistent/chrome

echo
echo "── skeleton render, no build ──────────────────────────────────"
DESC[R1]="each skeleton renders styled and dark from file:// and over a static server"
expect R1 0 'Render check holds' bash "$here/render-check.sh" "${browser_args[@]}" --work "$work/render"
DESC[R2]="a skeleton whose theme stylesheet is missing fails the render check"
d=$(mutate R2); edit "$d/page-landing.html" 's/href="theme-slate-emerald\.css"/href="theme-missing.css"/'
expect R2 1 'FAIL .*page-landing' bash "$here/render-check.sh" "${browser_args[@]}" --kit "$d" --work "$work/render-R2"

echo
echo "── Tailwind route ─────────────────────────────────────────────"
DESC[W1]="Tailwind build: layer order, token utilities, two-state dark variant, rendered cascade"
if [[ $tailwind -eq 1 ]]; then
  expect W1 0 'Tailwind route holds' bash "$here/tailwind-check.sh" "${browser_args[@]}" --work "$work/tailwind"
else
  skipped=$((skipped + 1)); echo "  SKIP W1   --no-tailwind given"
fi

echo
echo "── aggregate gate ─────────────────────────────────────────────"
DESC[K1]="check.sh fails and names the gate when one theme carries a non-colour property"
d=$(mutate K1); edit "$d/$theme" 's/(    color-scheme: dark;\n)/$1    padding: 1rem;\n/'
expect K1 1 'WEB KIT FAILED — gate\(s\): theme invariant$' bash "$repo/check.sh" --kit "$d" "${browser_args[@]}" --work "$work/check-K1"

echo
total=$((passed + failed))
echo "tests: $total run, $passed passed, $failed failed, $skipped skipped   (work: $work)"
if [[ $failed -ne 0 ]]; then
  echo "FAILED: ${failures[*]}"
  exit 1
fi
[[ -n "$remove_on_pass" ]] && rm -rf -- "$remove_on_pass"
exit 0
