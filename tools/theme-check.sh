#!/usr/bin/env bash
# Consistency-invariant gate for web-kit theme files.
#
# A theme file may define COLOUR ONLY. Any spacing, size, radius, font or layout
# declaration would let a theme swap move the page, which is the one thing the
# kit must make impossible (docs/web-style.md, "The consistency invariant").
#
# This is a strict ALLOW-LIST. A deny-list only proves the absence of the
# properties someone thought to ban; `border`, `box-sizing` and `white-space`
# all slipped past an earlier deny-list version. Here every line that is not
# explicitly permitted is a failure.
#
# Permitted in a theme file, and nothing else:
#   - comments and blank lines
#   - the wrapper:      @layer token {           }
#   - the selectors:    :root {  |  :root[data-theme="light"|"dark"] {
#   - one property:     color-scheme: <keywords>;
#   - colour tokens:    --c-<name>-<stop>: <colour>;
#                       --color-<name>: <colour>;
#     where <colour> is exactly one colour expression:
#       oklch(L C H) | oklch(L C H / A) | var(--token) | transparent | currentColor
#       | light-dark(<colour>, <colour>)
#     with plain numbers only. Hex, rgb() and hsl() are refused by the OKLCH-only
#     rule; a unit, a calc() or any other value is refused because it is not a
#     colour.
#
# Every file must also define an identical token set: a theme that omits a token
# is incomplete, and one that adds a token has invented a new contract.
#
# Usage:
#   theme-check.sh [--kit DIR] [THEME_FILE ...]
#     --kit DIR    check DIR/theme-*.css (default: kit/ beside this tools/ dir)
#     THEME_FILE   check exactly these files instead
#
# Exit 0 = every file is colour-only and defines the same token set as its peers.
# Exit 1 = a violation (each one is printed with file and offending line).
# Exit 2 = usage error or no theme files found.

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
kit="$here/../kit"
files=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --kit) [[ $# -ge 2 ]] || { echo "theme-check: --kit needs a directory" >&2; exit 2; }
           kit=$2; shift 2 ;;
    -h|--help) sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "theme-check: unknown option $1" >&2; exit 2 ;;
    *) files+=("$1"); shift ;;
  esac
done
if [[ ${#files[@]} -eq 0 ]]; then
  shopt -s nullglob
  files=("$kit"/theme-*.css)
  shopt -u nullglob
fi
[[ ${#files[@]} -gt 0 ]] || { echo "theme-check: no theme files found in $kit" >&2; exit 2; }

# --- The allow-list -------------------------------------------------------
PAT_OPEN_LAYER='^@layer[[:space:]]+token[[:space:]]*\{$'
PAT_SELECTOR='^:root(\[data-theme="(light|dark)"\])?[[:space:]]*\{$'
PAT_CLOSE='^\}$'
PAT_SCHEME='^color-scheme:[[:space:]]*(light|dark|normal)([[:space:]]+(light|dark))*;$'
PAT_TOKEN='^--(c-[a-z]+-(50|100|200|300|400|500|600|700|800|900|950)|color-[a-z]+(-[a-z]+)*):[[:space:]]*[^;]+;$'
PAT_BADCOLOUR='#[0-9a-fA-F]{3,8}|(^|[^a-z-])(rgba?|hsla?|hwb|lab|lch|color)\('

# A value is a colour when repeatedly collapsing every innermost colour term to
# `C` leaves exactly `C`. The grammar is closed: nothing outside it survives.
# Reads "--token: value;" lines on stdin and prints each line whose value fails.
non_colour_lines() {
  perl -ne '
    next unless /^\s*(--[a-z0-9-]+)\s*:\s*(.+?);\s*$/;
    my ($line, $v) = ($_, $2);
    my $n = qr/(?:\d+(?:\.\d+)?|\.\d+)/;
    for (1..16) {
      my $before = $v;
      $v =~ s/\boklch\(\s*$n\s+$n\s+$n(?:\s*\/\s*$n)?\s*\)/C/g;
      $v =~ s/\bvar\(\s*--[a-z0-9-]+\s*\)/C/g;
      $v =~ s/\b(?:transparent|currentColor)\b/C/g;
      $v =~ s/\blight-dark\(\s*C\s*,\s*C\s*\)/C/g;
      last if $v eq $before;
    }
    if ($v ne "C") { $line =~ s/^\s+|\s+$//g; print "$line\n"; }
  '
}

fail=0
declare -a shapes=()

for f in "${files[@]}"; do
  name=$(basename "$f")
  if [[ ! -r "$f" ]]; then
    echo "  FAIL $name: cannot read $f"
    fail=1
    continue
  fi
  problems=0
  body=$(perl -0pe 's{/\*.*?\*/}{}gs' "$f")

  while IFS= read -r raw; do
    line=${raw#"${raw%%[![:space:]]*}"}
    line=${line%"${line##*[![:space:]]}"}
    [[ -z "$line" ]] && continue

    ok=0
    for pat in "$PAT_OPEN_LAYER" "$PAT_SELECTOR" "$PAT_CLOSE" "$PAT_SCHEME" "$PAT_TOKEN"; do
      if [[ "$line" =~ $pat ]]; then ok=1; break; fi
    done
    if [[ $ok -eq 0 ]]; then
      echo "  FAIL $name: line not permitted in a theme file -> $line"
      problems=1
    fi
  done <<< "$body"

  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    if [[ "$line" =~ $PAT_BADCOLOUR ]]; then
      echo "  FAIL $name: non-OKLCH colour -> $line"
    else
      echo "  FAIL $name: value is not a colour expression -> $line"
    fi
    problems=1
  done < <(printf '%s\n' "$body" | non_colour_lines)

  # `|| true` on both: grep exits 1 when a file defines no token, and under
  # `set -e` that would end the script silently. The empty case is reported.
  shape=$(printf '%s\n' "$body" | { grep -oE '^\s*--[a-z0-9-]+' || true; } | tr -d ' ' | sort | md5sum | cut -c1-12)
  count=$(printf '%s\n' "$body" | grep -cE '^\s*--' || true)
  shapes+=("$shape $name $count")
  if [[ $count -eq 0 ]]; then
    echo "  FAIL $name: defines no colour token (empty, comment-only or unreadable body)"
    problems=1
  fi

  if [[ $problems -eq 0 ]]; then
    echo "  ok   $name ($count colour tokens)"
  else
    fail=1
  fi
done

echo
uniq_shapes=$(printf '%s\n' "${shapes[@]}" | awk '{print $1}' | sort -u | wc -l)
if [[ "$uniq_shapes" -ne 1 ]]; then
  echo "FAIL: theme files do not define an identical token set (token-set hash, file, token count):"
  printf '  %s\n' "${shapes[@]}"
  fail=1
else
  echo "ok   all ${#shapes[@]} themes define an identical token set"
fi

if [[ $fail -ne 0 ]]; then
  echo
  echo "Consistency invariant VIOLATED — see docs/web-style.md, \"The consistency invariant\""
  exit 1
fi
echo "Consistency invariant holds: colour-only, identical token sets."
