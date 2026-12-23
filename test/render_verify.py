"""Judge the captures written by render-check.sh against the theme tokens.

Expected colours come from the analytic resolver in tools/contrast-check.py,
which gamut-verify.sh separately proves equal to browser-painted pixels.
"""
import glob
import importlib
import json
import os
import struct
import sys
import zlib
from collections.abc import Sequence

WORK, KIT, TOOLS = os.environ['WORK'], os.environ['KIT'], os.environ['TOOLS']
N_PAGES = int(os.environ['N_PAGES'])
WIDTHS = (320, 500, 1280)
PREFS = ('light', 'dark')

sys.dont_write_bytecode = True   # importing the gate must not litter tools/
sys.path.insert(0, TOOLS)
cc = importlib.import_module('contrast-check')

RGB8 = tuple[int, int, int]


def token_rgb(theme_file: str, token: str, mode: str) -> RGB8 | None:
    """Expected sRGB of a token, or None when the theme file is absent."""
    path = os.path.join(KIT, theme_file)
    if not os.path.isfile(path):
        return None
    linear = cc.resolve(token, cc.parse_theme(path), mode)
    return None if linear is None else cc.to_srgb8(linear)


def close(a: Sequence[int] | None, b: Sequence[int] | None, tol: int = 1) -> bool:
    return a is not None and b is not None and all(abs(x - y) <= tol for x, y in zip(a, b))


def png_pixel(path: str, x: int, y: int) -> RGB8:
    """Return (r, g, b) at (x, y) of an 8-bit, non-interlaced RGB or RGBA PNG."""
    data = open(path, 'rb').read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(f'{path}: not a PNG')
    pos, idat, width = 8, b'', None
    while pos < len(data):
        length, kind = struct.unpack('>I4s', data[pos:pos + 8])
        chunk = data[pos + 8:pos + 8 + length]
        if kind == b'IHDR':
            width, height, depth, ctype, _, _, interlace = struct.unpack('>IIBBBBB', chunk)
            if depth != 8 or ctype not in (2, 6) or interlace:
                raise ValueError(f'{path}: unsupported PNG layout')
            bpp = 3 if ctype == 2 else 4
        elif kind == b'IDAT':
            idat += chunk
        pos += 12 + length
    raw, stride, prev = zlib.decompress(idat), width * bpp, bytearray(width * bpp)
    for row in range(y + 1):
        start = row * (stride + 1)
        ftype, line = raw[start], bytearray(raw[start + 1:start + 1 + stride])
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if ftype == 1:
                line[i] = (line[i] + a) & 255
            elif ftype == 2:
                line[i] = (line[i] + b) & 255
            elif ftype == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
    r, g, b = prev[x * bpp:x * bpp + 3]
    return (r, g, b)


failures: list[str] = []

# Route A — file:// screenshots.
for page in sorted(glob.glob(os.path.join(KIT, 'page-*.html'))):
    name = os.path.basename(page)[:-5]
    theme = next((ln.split('href="')[1].split('"')[0] for ln in open(page)
                  if 'rel="stylesheet"' in ln and 'theme-' in ln), None)
    shot = os.path.join(WORK, f'file-{name}.png')
    want = token_rgb(theme, '--color-bg', 'dark') if theme else None
    if not os.path.exists(shot):
        failures.append(f'{name}: file:// screenshot missing')
        continue
    got = png_pixel(shot, 2, 2)
    status = 'ok  ' if close(got, want) else 'FAIL'
    print(f'  {status} file://  {name:16} ground {got} want dark --color-bg {want} ({theme})')
    if status == 'FAIL':
        failures.append(f'{name}: file:// ground {got} != {want}')

# Route B — live-document probe records.
records = [json.loads(line) for line in open(os.path.join(WORK, 'probe.jsonl')) if line.strip()]
expected = N_PAGES * len(WIDTHS) * len(PREFS)
if len(records) != expected:
    failures.append(f'probe produced {len(records)} record(s), expected {expected}')
for r in records:
    label = f"{r['page']:20} {r['pref']:5} pref {r['vw']:>4}px"
    theme = r['theme']
    problems = []
    if not theme:
        problems.append('no theme stylesheet linked')
    elif not os.path.isfile(os.path.join(KIT, theme)):
        problems.append(f'linked theme {theme} does not exist in the kit')
    else:
        dark_bg = token_rgb(theme, '--color-bg', 'dark')
        light_bg = token_rgb(theme, '--color-bg', 'light')
        dark_text = token_rgb(theme, '--color-text', 'dark')
        if not close(r['bg'][:3], dark_bg):
            problems.append(f"ground {r['bg'][:3]} != dark --color-bg {dark_bg}")
        if not close(r['text'][:3], dark_text):
            problems.append(f"text {r['text'][:3]} != dark --color-text {dark_text}")
        if not close(r['bgNoAttr'][:3], dark_bg):
            problems.append(f"no data-theme gives {r['bgNoAttr'][:3]}, not dark {dark_bg}")
        if not close(r['bgLight'][:3], light_bg):
            problems.append(f"data-theme=light gives {r['bgLight'][:3]}, not light {light_bg}")
    if not r['framed'] and r['prefersDark'] != (r['pref'] == 'dark'):
        problems.append(f"requested {r['pref']} preference was not in effect")
    if r['width'] != r['vw']:
        problems.append(f"viewport {r['width']}px, requested {r['vw']}px")
    unloaded = [href for href, ok in r['sheets'] if not ok]
    if len(r['sheets']) != 2 or unloaded:
        problems.append(f"stylesheets {r['sheets']}")
    if r['dataTheme'] != 'dark':
        problems.append(f"root data-theme is {r['dataTheme']!r}, not 'dark'")
    if r['colorScheme'] != 'dark':
        problems.append(f"root color-scheme is {r['colorScheme']!r}")
    if r['pageDisplay'] != 'flex':
        problems.append(f".page display is {r['pageDisplay']!r} — base.css layout not applied")
    if r['hScroll']:
        problems.append('horizontal page scroll')
    print(f"  {'ok  ' if not problems else 'FAIL'} probe   {label}  prefers-dark={'(framed)' if r['framed'] else str(r['prefersDark']).lower()}"
          + ('' if not problems else '  ' + '; '.join(problems)))
    if problems:
        failures.append(f'{label}: ' + '; '.join(problems))

print()
print(f'skeletons: {N_PAGES}   file:// captures: {N_PAGES}   probe records: {len(records)} of {expected}')
if failures:
    print(f'RENDER CHECK FAILED — {len(failures)} failure(s)')
    sys.exit(1)
print('Render check holds: every skeleton renders styled and dark with no build, at 320, 500 and 1280 px, '
      'under light and dark OS preference.')
