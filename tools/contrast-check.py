#!/usr/bin/env python3
"""Token-level WCAG 2.2 contrast gate for web-kit themes.

Contrast is verified on the TOKENS, in both modes, for every theme, so any page
built from them inherits the pass and no per-page colour check is needed
(docs/web-style.md, "Contrast gate").

Each theme file's own OKLCH primitives and light-dark() semantic mapping are
resolved, converted OKLCH -> OKLab -> linear sRGB (clamped to the sRGB gamut),
and the WCAG relative-luminance ratio is computed for every required pair. A
required pair that cannot be resolved is a failure, not a skip.

Usage:
  contrast-check.py [--kit DIR] [THEME_FILE ...]
    --kit DIR    check DIR/theme-*.css (default: kit/ beside this tools/ dir)
    THEME_FILE   check exactly these files instead

Exit 0 = every required pair passes in every theme and both modes.
Exit 1 = a pair below its threshold, or an untestable pair (each is printed).
Exit 2 = usage error or no theme files found.

The module is also imported by gamut-verify.sh, render_verify.py and
tailwind-check.sh, which compare this analytic conversion with pixels a browser
actually paints. The file name carries a hyphen, so they import it as
`sys.path.insert(0, tools_dir); importlib.import_module('contrast-check')`.
"""
import argparse
import math
import re
import sys
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent / "kit"
MODES = ("light", "dark")

LinearRGB = tuple[float, float, float]
Decls = dict[str, str]

# --- OKLCH -> linear sRGB -------------------------------------------------

def oklch_to_linear_srgb(L: float, C: float, H: float) -> LinearRGB:
    """Convert OKLCH to linear-light sRGB, each channel clamped to [0, 1]."""
    h = math.radians(H)
    a, b = C * math.cos(h), C * math.sin(h)
    l_ = L + 0.3963377774 * a + 0.2158037573 * b
    m_ = L - 0.1055613458 * a - 0.0638541728 * b
    s_ = L - 0.0894841775 * a - 1.2914855480 * b
    l, m, s = l_ ** 3, m_ ** 3, s_ ** 3
    r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
    g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
    bl = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
    return (min(1.0, max(0.0, r)), min(1.0, max(0.0, g)), min(1.0, max(0.0, bl)))


def to_srgb8(lin_rgb: LinearRGB) -> tuple[int, int, int]:
    """Encode linear-light sRGB as the 8-bit channels a browser paints.

    The one sRGB transfer function shared by every check that compares the
    analytic conversion with rendered pixels; a second copy would let the two
    definitions of "matches the browser" drift apart.
    """
    def encode(v: float) -> int:
        v = 12.92 * v if v <= 0.0031308 else 1.055 * (v ** (1 / 2.4)) - 0.055
        return round(max(0.0, min(1.0, v)) * 255)
    r, g, b = lin_rgb
    return (encode(r), encode(g), encode(b))


def relative_luminance(lin_rgb: LinearRGB) -> float:
    r, g, b = lin_rgb
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(c1: LinearRGB, c2: LinearRGB) -> float:
    l1, l2 = relative_luminance(c1), relative_luminance(c2)
    if l1 < l2:
        l1, l2 = l2, l1
    return (l1 + 0.05) / (l2 + 0.05)


# --- Theme parsing --------------------------------------------------------

OKLCH = re.compile(r'oklch\(\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*(?:/\s*([\d.]+)\s*)?\)')
DECL = re.compile(r'^\s*(--[a-z0-9-]+)\s*:\s*(.+?);\s*$', re.M)
LIGHTDARK = re.compile(r'light-dark\(\s*(.+?)\s*,\s*(.+?)\s*\)$')
VAR = re.compile(r'var\(\s*(--[a-z0-9-]+)\s*\)')


def parse_theme(path: str | Path) -> Decls:
    """Return {token: value} for every custom property declared in a theme file."""
    src = re.sub(r'/\*.*?\*/', '', Path(path).read_text(encoding='utf-8'), flags=re.S)
    return dict(DECL.findall(src))


def resolve(name: str, decls: Decls, mode: str, depth: int = 0) -> LinearRGB | None:
    """Resolve a token to linear sRGB for the given mode, or None if it cannot be
    resolved to an opaque colour (missing, malformed, cyclic or alpha-valued)."""
    if depth > 8 or name not in decls:
        return None
    value = decls[name].strip()

    md = LIGHTDARK.match(value)
    if md:
        value = (md.group(1) if mode == 'light' else md.group(2)).strip()

    mv = VAR.fullmatch(value)
    if mv:
        return resolve(mv.group(1), decls, mode, depth + 1)

    mo = OKLCH.fullmatch(value)
    if mo:
        if mo.group(4) is not None:      # alpha present — not a solid pair
            return None
        return oklch_to_linear_srgb(float(mo.group(1)), float(mo.group(2)), float(mo.group(3)))
    return None


# --- The required pairs ---------------------------------------------------

SURFACES = ['--color-bg', '--color-surface', '--color-surface-raised', '--color-surface-sunken']
INTENTS = ['cta', 'accent', 'success', 'warning', 'danger', 'info']


def required_pairs() -> list[tuple[str, str, float]]:
    """Every (foreground, background, minimum ratio) a theme must clear, per mode."""
    pairs: list[tuple[str, str, float]] = []
    for fg in ('--color-text', '--color-text-strong', '--color-text-muted'):
        for bg in SURFACES:
            pairs.append((fg, bg, 4.5))
    for i in INTENTS:
        pairs.append((f'--color-{i}-text', f'--color-{i}-subtle', 4.5))
        # Real rendered contexts, not just the token contract: base.css puts
        # -text tokens directly on plain surfaces — links use --color-cta-text,
        # field errors and danger menu items use --color-danger-text. Testing
        # only the -subtle pairing let a 2.06:1 link pass the gate.
        for bg in SURFACES:
            pairs.append((f'--color-{i}-text', bg, 4.5))
        # Each intent carries its OWN solid foreground: no single colour works on
        # both a deep blue and an amber, which is what a global inverse assumed.
        pairs.append((f'--color-{i}-on', f'--color-{i}', 4.5))
    # Non-text marks — status dots, chart keys. WCAG 2.2 SC 1.4.11 requires 3:1
    # for a graphical object that carries meaning. Marks use the -text grade; a
    # solid intent token is a fill and fails this at 1.93-2.49:1 in dark mode.
    # Kept as its own requirement although the 4.5:1 text rule above currently
    # implies it, so relaxing the text rule cannot silently relax the mark rule.
    for i in INTENTS:
        for bg in SURFACES:
            pairs.append((f'--color-{i}-text', bg, 3.0))

    # Selected-state boundary against its own fill — the pressed pill.
    pairs.append(('--color-cta-text', '--color-cta-subtle', 3.0))

    # State tokens are rendered with the same foreground as their rest state, so
    # they must be tested too — a hover that fails is a control that becomes
    # unreadable exactly when the user is aiming at it.
    pairs.append(('--color-cta-on', '--color-cta-hover', 4.5))
    # Control boundaries, against every surface a control can sit on. The field
    # background is --color-surface-sunken, so that pairing is load-bearing.
    for edge in ('--color-border-strong', '--color-ring'):
        for bg in SURFACES:
            pairs.append((edge, bg, 3.0))
    return pairs


Failure = tuple[str, str, str, float, float]
Untestable = tuple[str, str, str, str]


def check_theme(path: str | Path) -> tuple[int, list[Failure], list[Untestable]]:
    """Return (tested, failures, untestable) for one theme file, both modes.

    failures:   list of (mode, fg, bg, ratio, need)
    untestable: list of (mode, fg, bg, unresolved_token)
    """
    decls = parse_theme(path)
    tested = 0
    failures: list[Failure] = []
    untestable: list[Untestable] = []
    for mode in MODES:
        for fg, bg, need in required_pairs():
            cf, cb = resolve(fg, decls, mode), resolve(bg, decls, mode)
            if cf is None or cb is None:
                untestable.append((mode, fg, bg, fg if cf is None else bg))
                continue
            tested += 1
            ratio = contrast(cf, cb)
            if ratio < need:
                failures.append((mode, fg, bg, ratio, need))
    return tested, failures, untestable


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Token-level WCAG 2.2 contrast gate for web-kit themes.")
    ap.add_argument('--kit', default=str(KIT), help='directory holding theme-*.css (default: %(default)s)')
    ap.add_argument('files', nargs='*', help='theme files to check instead of --kit')
    args = ap.parse_args(argv)

    files = args.files or sorted(str(p) for p in Path(args.kit).glob('theme-*.css'))
    if not files:
        print(f'contrast-check: no theme files found in {args.kit}', file=sys.stderr)
        return 2

    total_tested = total_failed = total_untestable = 0
    for path in files:
        name = Path(path).name
        try:
            tested, failures, untestable = check_theme(path)
        except (OSError, UnicodeDecodeError) as exc:
            # Unreadable or not UTF-8: every required pair is untestable, printed
            # as a gate failure rather than a traceback.
            print(f'\n=== {name} ===\n  FAIL cannot read theme file: {exc}')
            total_untestable += len(required_pairs()) * len(MODES)
            continue
        total_tested += tested
        total_failed += len(failures)
        total_untestable += len(untestable)
        print(f'\n=== {name} ===')
        for mode in MODES:
            bad = [f for f in failures if f[0] == mode]
            skipped = [u for u in untestable if u[0] == mode]
            if not bad and not skipped:
                print(f'  {mode:5} ok   all pairs pass')
                continue
            if bad:
                print(f'  {mode:5} FAIL {len(bad)} pair(s) below threshold:')
                for _, fg, bg, ratio, need in bad:
                    print(f'         {ratio:5.2f}:1  (need {need})  {fg} on {bg}')
            if skipped:
                print(f'  {mode:5} FAIL {len(skipped)} required pair(s) UNTESTABLE:')
                for _, fg, bg, missing in skipped:
                    print(f'         cannot resolve {missing}  ({fg} on {bg})')

    total_required = len(required_pairs()) * len(MODES) * len(files)
    print()
    print(f'pairs required: {total_required}   tested: {total_tested}   untestable: {total_untestable}')
    if total_untestable:
        print(f'CONTRAST GATE FAILED — {total_untestable} required pair(s) could not be resolved '
              f'(missing, malformed, or alpha-valued token)')
        return 1
    if total_failed:
        print(f'CONTRAST GATE FAILED — {total_failed} pair(s) below threshold')
        return 1
    if total_tested != total_required:
        print(f'CONTRAST GATE FAILED — accounting error: {total_tested} tested vs {total_required} required')
        return 1
    print('Contrast gate holds: every required pair tested and passing, every theme, both modes.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
