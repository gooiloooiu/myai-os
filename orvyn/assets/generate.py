#!/usr/bin/env python3
"""Generates all Orvyn OS artwork (logo, icons, wallpapers, boot images).

Everything is original and drawn from code. Usage: generate.py OUTDIR
"""
import math
import os
import random
import sys

INK, PANEL, EMBER, TEAL, PAPER = "#0b1020", "#171f38", "#ff7a45", "#35e0c2", "#eef1fb"


def svg(w, h, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" '
            f'viewBox="0 0 {w} {h}">{body}</svg>\n')


def mark(cx, cy, r):
    """The Orvyn mark: an open orbit with a spark travelling on it."""
    a, b = math.radians(-20), math.radians(-70)
    x1, y1 = cx + r * math.cos(a), cy + r * math.sin(a)
    x2, y2 = cx + r * math.cos(b), cy + r * math.sin(b)
    sx, sy = cx + r * math.cos(math.radians(-45)), cy + r * math.sin(math.radians(-45))
    return (f'<path d="M{x1:.1f} {y1:.1f}A{r} {r} 0 1 1 {x2:.1f} {y2:.1f}" fill="none" '
            f'stroke="{TEAL}" stroke-width="{r * .26:.1f}" stroke-linecap="round"/>'
            f'<circle cx="{sx:.1f}" cy="{sy:.1f}" r="{r * .24:.1f}" fill="{EMBER}"/>')


def tile(glyph, top="#26345c", bottom="#121a30"):
    return svg(64, 64,
               f'<defs><linearGradient id="t" x1="0" y1="0" x2="0" y2="1">'
               f'<stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/>'
               f'</linearGradient></defs><rect x="3" y="3" width="58" height="58" rx="15" '
               f'fill="url(#t)"/>{glyph}')


def line(d, color=PAPER, width=4):
    return (f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}" '
            'stroke-linecap="round" stroke-linejoin="round"/>')


ICONS = {
    "orvyn-logo": svg(64, 64, mark(32, 32, 22)),
    "orvyn-files": tile(f'<path d="M14 21h13l5 5h18v21H14z" fill="{TEAL}"/>'
                        f'<path d="M14 30h36v17H14z" fill="#7cf0db"/>'),
    "orvyn-terminal": tile(line("M18 22l11 10-11 10", TEAL, 5) + line("M34 43h13", EMBER, 5)),
    "orvyn-monitor": tile(line("M13 36h9l6-17 9 30 6-18 3 5h6", TEAL)),
    "orvyn-settings": tile(line("M16 22h32M16 32h32M16 42h32") +
                           f'<circle cx="24" cy="22" r="5" fill="{EMBER}"/>'
                           f'<circle cx="41" cy="32" r="5" fill="{TEAL}"/>'
                           f'<circle cx="29" cy="42" r="5" fill="{EMBER}"/>'),
    "orvyn-notes": tile(f'<rect x="18" y="14" width="28" height="36" rx="4" fill="{PAPER}"/>' +
                        line("M24 25h16M24 33h16M24 41h9", "#3a4670", 3)),
    "orvyn-assistant": tile(f'<path d="M32 13l5 14 14 5-14 5-5 14-5-14-14-5 14-5z" fill="{EMBER}"/>'
                            f'<circle cx="46" cy="18" r="4" fill="{TEAL}"/>', "#3a2a55", "#171230"),
    "orvyn-welcome": tile(mark(32, 32, 17)),
    "orvyn-installer": tile(line("M32 13v24M22 28l10 10 10-10", TEAL, 5) +
                            line("M17 40v9h30v-9", EMBER, 5)),
    "orvyn-power": svg(64, 64, line("M32 12v20", PAPER, 6) +
                       line("M21 20a21 21 0 1 0 22 0", PAPER, 6)),
    "orvyn-web": tile(f'<circle cx="32" cy="32" r="18" fill="none" stroke="{TEAL}" stroke-width="4"/>' +
                      line("M14 32h36M32 14c-12 10-12 26 0 36M32 14c12 10 12 26 0 36", TEAL, 3)),
    "orvyn-folder": svg(64, 64, f'<path d="M6 14h19l7 7h26v33H6z" fill="#1fb89e"/>'
                                f'<path d="M6 26h52v28H6z" fill="{TEAL}"/>'),
    "orvyn-document": svg(64, 64, f'<path d="M13 5h27l12 12v42H13z" fill="{PAPER}"/>'
                                  f'<path d="M40 5v12h12z" fill="#aab3d6"/>' +
                          line("M21 29h23M21 38h23M21 47h14", "#56618c", 3)),
}


def wallpaper(name, c1, c2, seed, w=1920, h=1080):
    r = random.Random(seed)
    body = (f'<defs><linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">'
            f'<stop offset="0" stop-color="{INK}"/><stop offset="1" stop-color="#161b3a"/>'
            f'</linearGradient><radialGradient id="a"><stop offset="0" stop-color="{c1}" stop-opacity=".5"/>'
            f'<stop offset="1" stop-color="{c1}" stop-opacity="0"/></radialGradient>'
            f'<radialGradient id="b"><stop offset="0" stop-color="{c2}" stop-opacity=".42"/>'
            f'<stop offset="1" stop-color="{c2}" stop-opacity="0"/></radialGradient></defs>'
            f'<rect width="{w}" height="{h}" fill="url(#bg)"/>'
            f'<ellipse cx="{w * .2}" cy="{h * .85}" rx="{w * .55}" ry="{h * .6}" fill="url(#a)"/>'
            f'<ellipse cx="{w * .85}" cy="{h * .15}" rx="{w * .45}" ry="{h * .55}" fill="url(#b)"/>')
    for _ in range(220):
        body += (f'<circle cx="{r.random() * w:.0f}" cy="{r.random() * h:.0f}" '
                 f'r="{r.uniform(.5, 1.8):.1f}" fill="{PAPER}" opacity="{r.uniform(.15, .7):.2f}"/>')
    for i in range(6):
        body += (f'<ellipse cx="{w * .72}" cy="{h * .62}" rx="{170 + i * 120}" ry="{60 + i * 42}" '
                 f'transform="rotate(-18 {w * .72} {h * .62})" fill="none" stroke="{c1 if i % 2 else c2}" '
                 f'stroke-width="1.5" opacity="{.55 - i * .07:.2f}"/>')
    body += f'<circle cx="{w * .72}" cy="{h * .62}" r="46" fill="{c2}" opacity=".9"/>'
    return svg(w, h, body)


WALLPAPERS = {
    "Orbit": (TEAL, EMBER, 1),
    "Ember": (EMBER, "#ffc857", 2),
    "Lagoon": ("#2f80ff", TEAL, 3),
    "Nebula": ("#9d5cff", "#ff4f9a", 4),
}


def main(out):
    for sub in ("icons", "wallpapers", "plymouth"):
        os.makedirs(os.path.join(out, sub), exist_ok=True)

    def put(path, text):
        with open(os.path.join(out, path), "w", encoding="utf-8") as fh:
            fh.write(text)

    for name, data in ICONS.items():
        put(f"icons/{name}.svg", data)
    for name, args in WALLPAPERS.items():
        put(f"wallpapers/{name}.svg", wallpaper(name, *args))
    # Boot screen pieces (converted to PNG by the build).
    put("plymouth/logo.svg", svg(220, 220, mark(110, 110, 74)))
    put("plymouth/back.svg", svg(8, 8, f'<rect width="8" height="8" fill="{INK}"/>'))
    put("plymouth/dot.svg", svg(16, 16, f'<circle cx="8" cy="8" r="7" fill="{EMBER}"/>'))
    put("plymouth/name.svg", svg(360, 70,
        f'<text x="180" y="50" text-anchor="middle" font-family="DejaVu Sans" font-size="40" '
        f'letter-spacing="10" fill="{PAPER}">ORVYN</text>'))


if __name__ == "__main__":
    main(sys.argv[1])
