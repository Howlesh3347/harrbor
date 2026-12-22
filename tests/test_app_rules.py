#!/usr/bin/env python3
"""Rules from AGENTS.md that are easy to break by accident.

* No console programs: each one opens its own terminal window on Windows.
* One window style: only window.dart may build a window, and nothing dims the
  screen behind it.
* Smooth scrolling: no live blur over content, one scrolling page.
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILES = [p for d in ("app/lib", "packages") for p in (ROOT / d).rglob("*.dart") if "/test/" not in p.as_posix()]
CONSOLE = re.compile(
    r"Process\.(?:run|start|runSync)\(\s*['\"](?:[^'\"]*[\\/])?"
    r"(cmd|powershell|pwsh|tar|tasklist|find|ping|robocopy|start|where|taskkill)(?:\.exe)?['\"]",
    re.I,
)


def main() -> int:
    failures = []
    for path in FILES:
        text = path.read_text(encoding="utf-8")
        rel = path.relative_to(ROOT).as_posix()
        for m in CONSOLE.finditer(text):
            failures.append(f"{rel}: starts the console program '{m.group(1)}'")
        for m in re.finditer(r"barrierColor:\s*([^,\n]+)", text):
            if "transparent" not in m.group(1):
                failures.append(f"{rel}: dims the screen (barrierColor {m.group(1)})")
        if "BackdropFilter(" in text and not rel.endswith("half_dial.dart"):
            failures.append(f"{rel}: live blur is redone on every frame; blur the wallpaper once with HarrborWallpaperBackdrop")
        if "features/" in rel and re.search(r"\bListView[.(]", text):
            failures.append(f"{rel}: use HarrborPage, which glides on the mouse wheel and builds rows as needed")
        if "features/" in rel or "/mod_" in rel:
            for m in re.finditer(r"\b(AlertDialog|SnackBar|showDialog|showModalBottomSheet)\(", text):
                failures.append(f"{rel}: uses {m.group(1)} instead of the shared Harrbor one")
    for f in failures:
        print("FAIL", f)
    if not failures:
        print("App rules OK")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
