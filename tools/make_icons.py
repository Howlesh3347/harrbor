#!/usr/bin/env python3
"""Draws the app icon for every logo in Settings.

Run after changing a logo in packages/harrbor_design/lib/src/umbrel_primitives.dart.
Needs rsvg-convert and Pillow. Writes the Windows .ico, the Android launcher
images, and one Android launcher icon per logo.
"""

import io
import math
import pathlib
import subprocess

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
RES = ROOT / "app/android/app/src/main/res"
ICO = ROOT / "app/windows/runner/resources/app_icon.ico"
TOP, BOTTOM = "#17304F", "#117C84"
DEFAULT = "night"
DENSITIES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def _arc(cx, cy, r, start, sweep):
    a, b = start, start + sweep
    return (
        f"M{cx + r * math.cos(a):.4f},{cy + r * math.sin(a):.4f}"
        f"A{r},{r} 0 0 1 {cx + r * math.cos(b):.4f},{cy + r * math.sin(b):.4f}"
    )


def _circle(cx, cy, r):
    return _arc(cx, cy, r, 0, math.pi) + _arc(cx, cy, r, math.pi, math.pi)


PI = math.pi
# Same shapes as _BrandMarkPainter, for a mark 1 high and centred on x = 0.
MARKS = {
    "umbrella": "M-.62,.8Q0,-.16 .62,.8Q.38,.66 .2,.8Q0,.66 -.2,.8Q-.38,.66 -.62,.8",
    "anchor": _circle(0, 0.22, 0.11)
    + "M0,.33L0,.86M-.22,.45L.22,.45M-.34,.65Q-.3,.9 0,.86Q.3,.9 .34,.65",
    "night": _arc(0, 0.66, 0.44, PI, PI) + "M-.46,.72Q0,.56 .46,.72M-.24,.86L.24,.86",
    "lighthouse": "M-.22,.88L-.11,.34L.11,.34L.22,.88ZM-.14,.2L0,.1L.14,.2"
    "M-.38,.24L-.22,.26M.22,.26L.38,.24",
    "beacon": _circle(0, 0.5, 0.12)
    + _arc(0, 0.5, 0.30, PI * 0.72, PI * 0.56)
    + _arc(0, 0.5, 0.30, -PI * 0.28, PI * 0.56),
    "compass": _circle(0, 0.5, 0.38) + "M0,.22L.11,.5L0,.78L-.11,.5Z",
    "wave": "M-.55,.6C-.3,.22 -.05,.85 .2,.45Q.38,.22 .55,.5",
    "sail": "M-.04,.14L-.04,.74M-.04,.16Q.32,.42 .28,.68L-.04,.68M-.36,.78Q0,.94 .38,.78",
    "monogram": "M-.26,.16L-.26,.84M.26,.16L.26,.84M-.26,.5L.26,.5",
}


def svg(mark, size, *, corner=0.22, mark_height=0.56, background=True):
    s = mark_height * 100
    bg = f'<rect width="100" height="100" rx="{corner * 100}" fill="url(#g)"/>' if background else ""
    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="{size}" height="{size}">
<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{TOP}"/><stop offset="1" stop-color="{BOTTOM}"/></linearGradient></defs>
{bg}<path transform="translate(50 {50 - s / 2}) scale({s})" d="{MARKS[mark]}" fill="none" stroke="#fff" stroke-width=".11" stroke-linecap="round" stroke-linejoin="round"/></svg>"""


def png(*args, **kw):
    out = subprocess.run(["rsvg-convert", "-f", "png"], input=svg(*args, **kw).encode(), capture_output=True, check=True)
    return Image.open(io.BytesIO(out.stdout)).convert("RGBA")


def vector(mark):
    # 108 dp canvas; launchers show the middle 72 and may crop to a 66 circle.
    s = 40
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- Made by tools/make_icons.py -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <group
        android:scaleX="{s}"
        android:scaleY="{s}"
        android:translateX="54"
        android:translateY="{54 - s / 2:g}">
        <path
            android:pathData="{MARKS[mark]}"
            android:strokeWidth="0.11"
            android:strokeColor="#FFFFFFFF"
            android:strokeLineCap="round"
            android:strokeLineJoin="round" />
    </group>
</vector>
"""


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def main():
    note = '<?xml version="1.0" encoding="utf-8"?>\n<!-- Made by tools/make_icons.py -->\n'
    ns = 'xmlns:android="http://schemas.android.com/apk/res/android"'
    write(RES / "drawable/launcher_background.xml", note + f"""<shape {ns} android:shape="rectangle">
    <gradient android:angle="270" android:startColor="{TOP}" android:endColor="{BOTTOM}" />
</shape>
""")
    for mark in MARKS:
        write(RES / f"drawable/launcher_mark_{mark}.xml", vector(mark))
        write(RES / f"drawable/launcher_{mark}.xml", note + f"""<layer-list {ns}>
    <item android:drawable="@drawable/launcher_background" />
    <item android:drawable="@drawable/launcher_mark_{mark}" />
</layer-list>
""")
        write(RES / f"drawable-anydpi-v26/launcher_{mark}.xml", note + f"""<adaptive-icon {ns}>
    <background android:drawable="@drawable/launcher_background" />
    <foreground android:drawable="@drawable/launcher_mark_{mark}" />
    <monochrome android:drawable="@drawable/launcher_mark_{mark}" />
</adaptive-icon>
""")
    for density, size in DENSITIES.items():
        folder = RES / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        png(DEFAULT, size).save(folder / "ic_launcher.png")
    sizes = [16, 24, 32, 48, 64, 128, 256]
    big = png(DEFAULT, 256)
    big.save(ICO, sizes=[(n, n) for n in sizes], append_images=[png(DEFAULT, n) for n in sizes[:-1]])
    print("Icons written for", ", ".join(MARKS))


if __name__ == "__main__":
    main()
