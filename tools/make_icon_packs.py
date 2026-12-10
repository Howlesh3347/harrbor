#!/usr/bin/env python3
"""Umbrel Studio dock icon packs: six of Umbrel's own dock icons in six styles, as 256 px SVGs.
Original artwork; the glyphs are simple geometric shapes drawn here."""
import math, os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "packs")
ICONS = ["files", "photos", "app-store", "machines", "settings", "live-usage"]
LABELS = {"files": "Files", "photos": "Photos", "app-store": "App Store", "machines": "Machines",
          "settings": "Settings", "live-usage": "Live Usage"}


def gear_path(cx, cy, r_out, r_in, teeth, tooth=0.42):
    pts = []
    step = 2 * math.pi / teeth
    for i in range(teeth):
        a = i * step - math.pi / 2
        for frac, r in ((-0.5, r_in), (-tooth / 2, r_in), (-tooth / 2 + 0.06, r_out), (tooth / 2 - 0.06, r_out), (tooth / 2, r_in)):
            t = a + frac * step
            pts.append((cx + r * math.cos(t), cy + r * math.sin(t)))
    return "M" + " L".join("%.1f %.1f" % p for p in pts) + " Z"


# Each glyph: (outline parts, filled accents). Drawn in a 256 box, roughly within 64..192.
# "o" = stroked shapes; "f" = small solid details. Stroke width is set by the style.
def glyph(name):
    if name == "files":
        return ['<path d="M62 92 q0-14 14-14 h32 l14 16 h58 q14 0 14 14 v62 q0 14-14 14 H76 q-14 0-14-14 Z"/>',
                '<path d="M62 116 h132"/>'], []
    if name == "photos":
        return ['<rect x="62" y="74" width="132" height="108" rx="18"/>',
                '<path d="M66 164 l38-40 30 30 18-18 38 38"/>'], ['<circle cx="158" cy="108" r="12"/>']
    if name == "app-store":
        return ['<rect x="64" y="64" width="54" height="54" rx="14"/>', '<rect x="138" y="64" width="54" height="54" rx="14"/>',
                '<rect x="64" y="138" width="54" height="54" rx="14"/>', '<path d="M165 142 v46 M142 165 h46"/>'], []
    if name == "machines":
        return ['<rect x="60" y="68" width="136" height="38" rx="12"/>', '<rect x="60" y="122" width="136" height="38" rx="12"/>',
                '<path d="M128 160 v20 M92 186 h72"/>'], ['<circle cx="84" cy="87" r="7"/>', '<circle cx="84" cy="141" r="7"/>']
    if name == "settings":
        return ['<path d="%s"/>' % gear_path(128, 128, 66, 50, 8), '<circle cx="128" cy="128" r="20"/>'], []
    if name == "live-usage":
        return ['<rect x="60" y="66" width="136" height="124" rx="22"/>',
                '<path d="M74 136 h26 l14-34 22 66 16-46 10 14 h20"/>'], []
    raise KeyError(name)


def svg(defs, body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">'
            "<defs>%s</defs>%s</svg>" % (defs, body))


def tile_shape(fill, extra=""):
    return '<rect x="8" y="8" width="240" height="240" rx="56" fill="%s"%s/>' % (fill, extra)


def glyph_g(name, stroke, fill_detail, width, extra=""):
    o, f = glyph(name)
    return ('<g fill="none" stroke="%s" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"%s>%s</g>'
            '<g fill="%s"%s>%s</g>') % (stroke, width, extra, "".join(o), fill_detail, extra, "".join(f))


# ---------------------------------------------------------------- styles
HUES = {"files": ("#4f8cff", "#2f5bd8"), "photos": ("#ff7a59", "#e8455e"), "app-store": ("#3ad0c0", "#1f8fd0"),
        "machines": ("#8b6cff", "#5a3fd6"), "settings": ("#9aa4b5", "#5d6676"), "live-usage": ("#4ad97a", "#1ea86a")}
PASTEL = {"files": ("#dbe7ff", "#2f5bd8"), "photos": ("#ffe1d6", "#d8452f"), "app-store": ("#d4f5ef", "#138a7c"),
          "machines": ("#e7e0ff", "#5a3fd6"), "settings": ("#e8eaef", "#4a5263"), "live-usage": ("#d9f7e3", "#178a52")}


def aurora(n):
    a, b = HUES[n]
    defs = ('<linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>'
            '<linearGradient id="h" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".28"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>') % (a, b)
    return svg(defs, tile_shape("url(#g)") + tile_shape("url(#h)") + glyph_g(n, "#fff", "#fff", 14))


def midnight(n):
    defs = ('<linearGradient id="t" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1b1f2e"/><stop offset="1" stop-color="#0b0d14"/></linearGradient>'
            '<linearGradient id="n" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#3ee8ff"/><stop offset="1" stop-color="#c45bff"/></linearGradient>'
            '<filter id="glow" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="5" result="b"/>'
            '<feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge></filter>')
    return svg(defs, tile_shape("url(#t)", ' stroke="#ffffff" stroke-opacity=".10" stroke-width="3"') +
               glyph_g(n, "url(#n)", "url(#n)", 12, ' filter="url(#glow)"'))


def pastel(n):
    bg, ink = PASTEL[n]
    return svg("", tile_shape(bg) + glyph_g(n, ink, ink, 14))


def frosted(n):
    defs = ('<linearGradient id="f" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".38"/>'
            '<stop offset="1" stop-color="#fff" stop-opacity=".16"/></linearGradient>')
    return svg(defs, tile_shape("url(#f)", ' stroke="#ffffff" stroke-opacity=".55" stroke-width="3"') + glyph_g(n, "#fff", "#fff", 13))


def sunset(n):
    defs = ('<linearGradient id="s" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffb347"/>'
            '<stop offset=".55" stop-color="#ff6a6a"/><stop offset="1" stop-color="#c94b9b"/></linearGradient>')
    return svg(defs, tile_shape("url(#s)") + glyph_g(n, "#fff", "#fff", 14))


def floating(n):
    defs = ('<filter id="d" x="-30%" y="-30%" width="160%" height="160%"><feDropShadow dx="0" dy="4" stdDeviation="6" '
            'flood-color="#000" flood-opacity=".55"/></filter>')
    return svg(defs, glyph_g(n, "#fff", "#fff", 15, ' filter="url(#d)"'))


STYLES = [("aurora", "Aurora", "A bright colour for each icon, glossy", aurora),
          ("midnight", "Midnight Neon", "Dark tiles, glowing cyan-to-violet lines", midnight),
          ("pastel", "Pastel", "Soft light tiles, coloured lines", pastel),
          ("frosted", "Frosted Glass", "See-through white glass; takes the colour of your wallpaper", frosted),
          ("sunset", "Sunset", "One warm gradient for all six, matching", sunset),
          ("floating", "Floating", "No tile at all: white line icons with a soft shadow", floating)]

if __name__ == "__main__":
    for sid, _, _, fn in STYLES:
        d = os.path.join(OUT, sid)
        os.makedirs(d, exist_ok=True)
        for n in ICONS:
            open(os.path.join(d, "dock-%s.svg" % n), "w").write(fn(n))
    print("wrote", len(STYLES) * len(ICONS), "icons to", OUT)
