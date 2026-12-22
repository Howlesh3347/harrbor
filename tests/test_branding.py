#!/usr/bin/env python3
"""The Android launcher icon must be the Harrbor icon used on Windows, not Flutter's default."""

import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "app", "android", "app", "src", "main", "res")
ICO = os.path.join(ROOT, "app", "windows", "runner", "resources", "app_icon.ico")
SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def _mean_diff(a: Image.Image, b: Image.Image) -> float:
    ba, bb = a.tobytes(), b.tobytes()
    return sum(abs(x - y) for x, y in zip(ba, bb)) / len(ba)


def main() -> int:
    ico = Image.open(ICO)
    ico.size = (256, 256)
    ref = ico.convert("RGBA")
    failures = []
    for density, size in SIZES.items():
        path = os.path.join(RES, f"mipmap-{density}", "ic_launcher.png")
        if not os.path.exists(path):
            failures.append(f"missing {path}")
            continue
        icon = Image.open(path).convert("RGBA")
        if icon.size != (size, size):
            failures.append(f"{density}: {icon.size}, expected {size}x{size}")
            continue
        diff = _mean_diff(icon, ref.resize((size, size), Image.LANCZOS))
        if diff > 12:
            failures.append(f"{density}: does not match the Windows icon (diff {diff:.1f})")
        layer = os.path.join(RES, f"mipmap-{density}", "ic_launcher_foreground.png")
        full = round(size * 108 / 48)
        if not os.path.exists(layer) or Image.open(layer).size != (full, full):
            failures.append(f"{density}: adaptive icon layer missing or not {full}x{full}")
    if not os.path.exists(os.path.join(RES, "mipmap-anydpi-v26", "ic_launcher.xml")):
        failures.append("no adaptive icon: Android would shrink the icon into a white circle")
    for f in failures:
        print("FAIL", f)
    if not failures:
        print("Launcher icons match the Harrbor icon")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
