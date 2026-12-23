#!/usr/bin/env python3
"""Every workflow that builds an APK must sign it with the release key.

Debug-signed test builds cannot update an installed Harrbor
(INSTALL_FAILED_UPDATE_INCOMPATIBLE), so CI and release builds share one
signing step.
"""

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WF = os.path.join(ROOT, ".github", "workflows")


def main() -> int:
    failures = []
    for name in sorted(os.listdir(WF)):
        text = open(os.path.join(WF, name), encoding="utf-8").read()
        for m in re.finditer(r"flutter build apk", text):
            before = text[: m.start()]
            job = before[before.rfind("\n  ", 0, before.rfind("runs-on")) :]
            if "uses: ./.github/actions/android-signing" not in job:
                failures.append(f"{name}: an APK build has no android-signing step before it")
    for f in failures:
        print("FAIL", f)
    if not failures:
        print("All APK builds use release signing")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
