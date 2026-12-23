#!/usr/bin/env bash
# Run the four web-kit gates. Run before shipping any change to kit/ and before
# adding a theme. This is the whole CI: a clean shell with bash, perl, python3
# and a Chromium-family browser is all it needs.
#
#   1. theme invariant  — themes are colour-only, OKLCH-only, identical token sets
#   2. base literals    — base.css names no colour and no un-named design value
#   3. contrast gate    — every required token pair, every theme, both modes
#   4. gamut verify     — the analytic OKLCH conversion matches rendered pixels
#
# Usage:
#   ./check.sh [--kit DIR] [--browser PATH] [--work DIR]
#     --kit DIR       kit directory to check (default: kit/ beside this script)
#     --browser PATH  Chromium-family executable for gate 4 ($WEB_KIT_BROWSER
#                     is honoured; see tools/lib/browser.sh for discovery)
#     --work DIR      keep gate 4's probe pages and captures in DIR
#
# Exit 0 only when all four gates pass.

set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
kit="$root/kit"
gamut_args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --kit)     [[ $# -ge 2 ]] || { echo "check: --kit needs a directory" >&2; exit 2; }; kit=$2; shift 2 ;;
    --browser|--work)
               [[ $# -ge 2 ]] || { echo "check: $1 needs a value" >&2; exit 2; }; gamut_args+=("$1" "$2"); shift 2 ;;
    -h|--help) sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "check: unknown argument $1" >&2; exit 2 ;;
  esac
done

rc=0
failed=()

echo "── 1. theme invariant ─────────────────────────────────────────"
bash "$root/tools/theme-check.sh" --kit "$kit" || { rc=1; failed+=("theme invariant"); }

echo
echo "── 2. base stylesheet literals ────────────────────────────────"
bash "$root/tools/base-check.sh" --base "$kit/base.css" --pages "$kit" || { rc=1; failed+=("base literals"); }

echo
echo "── 3. contrast gate ───────────────────────────────────────────"
# The per-theme report is long; print it in full only when the gate fails.
contrast_out=$(python3 "$root/tools/contrast-check.py" --kit "$kit")
contrast_rc=$?
if [[ $contrast_rc -eq 0 ]]; then
  printf '%s\n' "$contrast_out" | tail -2
else
  printf '%s\n' "$contrast_out"
  rc=1; failed+=("contrast")
fi

echo
echo "── 4. gamut verification ──────────────────────────────────────"
bash "$root/tools/gamut-verify.sh" --kit "$kit" "${gamut_args[@]}" || { rc=1; failed+=("gamut"); }

echo
if [[ $rc -eq 0 ]]; then
  echo "WEB KIT OK — all four gates pass."
else
  echo "WEB KIT FAILED — gate(s): ${failed[*]}"
fi
exit $rc
