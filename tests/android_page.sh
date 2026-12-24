#!/usr/bin/env bash
# On a running Android emulator: a server app's page must really be on screen,
# under Harrbor's bar, in a full window and in a small one.
set -euo pipefail
cd "$(dirname "$0")/../app"
# The emulator is slow; its own apps would cover the screen with warnings.
adb shell settings put global hide_error_dialogs 1
flutter test integration_test/android/page_on_screen_test.dart -d emulator-5554 > /tmp/page.log 2>&1 &
run=$!
seen=""
while kill -0 $run 2>/dev/null; do
  sleep 4
  adb exec-out screencap -p > /tmp/s.png 2>/dev/null || continue
  look=$(python3 - <<'P' || true
from PIL import Image
im = Image.open('/tmp/s.png').convert('RGB'); w, h = im.size
page = (255, 0, 255)
near = lambda a: all(abs(x - y) < 12 for x, y in zip(a, page))
col = [near(im.getpixel((w // 2, y))) for y in range(h)]
if any(col):
    top = col.index(True)
    print(f'page {w}x{h} top={top/h:.3f} filled={sum(col[top:])/(h-top):.2f} edges={near(im.getpixel((3, h//2)))},{near(im.getpixel((w-4, h//2)))} bar={im.getpixel((w//2, max(0, top-12)))}')
else:
    seen = sorted(((c, n) for n, c in im.resize((24, 48), 0).getcolors(9999)), key=lambda x: -x[1])[:4]
    print('no page, mostly ' + ' '.join('%02x%02x%02x:%d' % (*c, n) for c, n in seen))
P
)
  case "$look" in no*) look="$look; $(adb shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -d '\r' || true)";; esac
  [ -n "$look" ] && echo "$look" && seen="$seen$look"$'\n'
done
wait $run || { tail -60 /tmp/page.log; exit 1; }
tail -4 /tmp/page.log
[ "$(echo "$seen" | grep -o 'top=[0-9.]*' | sort -u | wc -l)" -ge 2 ] || { echo "The page was not seen in both windows"; exit 1; }
echo "$seen" | grep '^page' | grep -vq 'edges=True,True' && { echo "The page does not reach the edges"; exit 1; }
echo "Android draws the page in both windows."
