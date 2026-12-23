#!/usr/bin/env bash
# Verify the contrast gate's OKLCH -> sRGB conversion against a real browser.
#
# contrast-check.py converts OKLCH analytically. That is only trustworthy if it
# agrees with what a browser actually paints — particularly for values outside
# the sRGB gamut, where a naive clamp and the browser's gamut handling could
# diverge. This gate resolves every semantic token through headless Chromium,
# reads the painted pixel back off a canvas, and compares it with the analytic
# result for every theme in both modes. Ground truth wins: if they disagree, the
# checker is wrong, not the browser.
#
# A missing browser is a FAILURE, not a skip: an unverifiable gate that reports
# success converts "we did not check" into "we checked and it was fine".
#
# Usage:
#   gamut-verify.sh [--kit DIR] [--browser PATH] [--work DIR]
#     --kit DIR       theme directory (default: kit/ beside this tools/ dir)
#     --browser PATH  Chromium-family executable (default: see tools/lib/browser.sh;
#                     $WEB_KIT_BROWSER is honoured)
#     --work DIR      keep probe pages and captures in DIR (created if absent,
#                     never removed). Default: a private temporary directory
#                     that is removed on exit.
#
# Exit 0 = every opaque semantic token, every theme, both modes, matches the
#          painted pixel within 1/255 per channel (rounding).
# Exit 1 = mismatch, incomplete coverage, or no browser.  Exit 2 = usage error.

set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source-path=SCRIPTDIR source=lib/browser.sh
source "$here/lib/browser.sh"
kit="$here/../kit"
browser_arg=""
work=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --kit)     [[ $# -ge 2 ]] || { echo "gamut-verify: --kit needs a directory" >&2; exit 2; }; kit=$2; shift 2 ;;
    --browser) [[ $# -ge 2 ]] || { echo "gamut-verify: --browser needs a path" >&2; exit 2; }; browser_arg=$2; shift 2 ;;
    --work)    [[ $# -ge 2 ]] || { echo "gamut-verify: --work needs a directory" >&2; exit 2; }; work=$2; shift 2 ;;
    -h|--help) sed -n '2,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "gamut-verify: unknown argument $1" >&2; exit 2 ;;
  esac
done
kit=$(cd "$kit" 2>/dev/null && pwd) || { echo "gamut-verify: no such kit directory" >&2; exit 2; }

if ! BROWSER=$(find_browser "$browser_arg"); then
  echo "  FAIL no headless browser available — analytic conversion cannot be verified."
  echo "       Install Chromium or a Chromium headless shell, or pass --browser PATH."
  exit 1
fi

if [[ -n "$work" ]]; then
  mkdir -p "$work" && work=$(cd "$work" && pwd)
  cleanup_dir=""
else
  work=$(mktemp -d)
  cleanup_dir=$work
fi
trap 'stop_server "$work/.srv"; [[ -n "$cleanup_dir" ]] && rm -rf -- "$cleanup_dir"' EXIT

shopt -s nullglob
themes=("$kit"/theme-*.css)
shopt -u nullglob
[[ ${#themes[@]} -gt 0 ]] || { echo "gamut-verify: no theme files found in $kit" >&2; exit 2; }
cp "${themes[@]}" "$work"/

PORT=$(start_server "$work" "$work/.srv") || { echo "  FAIL local static server did not start"; exit 1; }
mapfile -t FLAGS < <(browser_flags "$work/profile")
echo "  browser: $BROWSER ($("$BROWSER" --version 2>/dev/null | head -1))"

cat > "$work/_probe.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8">
<link rel="stylesheet" href="THEMEFILE"></head><body><pre id="o"></pre><script>
document.documentElement.setAttribute('data-theme','MODE');
const toks=[...document.styleSheets].flatMap(s=>{try{return [...s.cssRules]}catch(e){return []}})
  .flatMap(r=>r.cssRules?[...r.cssRules]:[r])
  .flatMap(r=>r.style?[...r.style].filter(p=>p.startsWith('--color-')):[]);
const c=document.createElement('canvas');c.width=c.height=1;
const x=c.getContext('2d',{willReadFrequently:true});
const probe=document.createElement('div');document.body.appendChild(probe);
const out=[];
for(const t of [...new Set(toks)].sort()){
  probe.style.backgroundColor='var('+t+')';
  x.clearRect(0,0,1,1);x.fillStyle=getComputedStyle(probe).backgroundColor;x.fillRect(0,0,1,1);
  const d=x.getImageData(0,0,1,1).data;
  out.push(t+' '+d[0]+' '+d[1]+' '+d[2]+' '+d[3]);
}
document.getElementById('o').textContent=out.join('|');
</script></body></html>
HTML

for f in "${themes[@]}"; do
  t=$(basename "$f" .css); t=${t#theme-}
  for m in light dark; do
    sed "s|THEMEFILE|theme-$t.css|; s|MODE|$m|" "$work/_probe.html" > "$work/_p-$t-$m.html"
    "$BROWSER" "${FLAGS[@]}" --virtual-time-budget=2000 \
      --dump-dom "http://127.0.0.1:$PORT/_p-$t-$m.html" 2>/dev/null \
      | grep -o '<pre id="o">[^<]*</pre>' | sed 's|<pre id="o">||; s|</pre>||' | tr '|' '\n' \
      > "$work/px-$t-$m.txt"
  done
done

WORK="$work" KIT="$kit" TOOLS="$here" python3 - <<'PY'
import glob, importlib, os, sys
sys.dont_write_bytecode = True   # importing the gate must not litter tools/
sys.path.insert(0, os.environ['TOOLS'])
cc = importlib.import_module('contrast-check')
work, kit = os.environ['WORK'], os.environ['KIT']

themes = sorted(glob.glob(os.path.join(kit, 'theme-*.css')))
worst, n, bad, gaps = 0, 0, [], []
for path in themes:
    t = os.path.basename(path)[6:-4]
    decls = cc.parse_theme(path)
    for mode in cc.MODES:
        # Expected coverage: every semantic token the analytic resolver can
        # produce an opaque colour for. Derived, not hard-coded, so adding a
        # token widens the requirement automatically.
        expected = {tok for tok in decls
                    if tok.startswith('--color-') and cc.resolve(tok, decls, mode) is not None}
        pf = os.path.join(work, f'px-{t}-{mode}.txt')
        if not os.path.exists(pf) or os.path.getsize(pf) == 0:
            gaps.append(f'{t}/{mode}: capture missing or empty')
            continue
        seen = set()
        for line in open(pf):
            p = line.split()
            if len(p) != 5:
                continue
            tok, r, g, b, a = p[0], int(p[1]), int(p[2]), int(p[3]), int(p[4])
            if a != 255:
                continue          # alpha tokens are not solid pairs
            mine = cc.resolve(tok, decls, mode)
            if mine is None:
                continue
            seen.add(tok)
            got = cc.to_srgb8(mine)
            n += 1
            d = max(abs(got[0] - r), abs(got[1] - g), abs(got[2] - b))
            worst = max(worst, d)
            if d > 1:
                bad.append((t, mode, tok, got, (r, g, b), d))
        missing = expected - seen
        if missing:
            gaps.append(f'{t}/{mode}: {len(missing)} token(s) not compared, e.g. '
                        + ', '.join(sorted(missing)[:4]))

combos = len(themes) * len(cc.MODES)
print(f'  theme/mode combinations: {combos}   tokens cross-checked: {n}')
print(f'  worst per-channel difference: {worst}/255  (1 = rounding)')
if gaps:
    print(f'  FAIL incomplete coverage in {len(gaps)} combination(s):')
    for g in gaps[:10]:
        print('   ', g)
    sys.exit(1)
if bad:
    print(f'  MISMATCH — analytic conversion disagrees with the browser on {len(bad)} token(s):')
    for m in bad[:12]:
        print('   ', m)
    sys.exit(1)
print(f'  ok   every expected opaque token compared in all {combos} combinations, and all match')
PY
