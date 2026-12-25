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

# Another app shares a picture with Harrbor, through Android's share menu.
python3 - <<'P'
import random
from PIL import Image
im = Image.new('RGB', (64, 64)); im.putdata([tuple(random.randrange(256) for _ in range(3)) for _ in range(4096)])
im.save('/tmp/harrbor_share.png')
P
# The storage is not there right after the phone has started.
for _ in $(seq 20); do
  adb push /tmp/harrbor_share.png /sdcard/Pictures/harrbor_share.png >/dev/null 2>&1 && break
  sleep 3
done
adb shell content call --uri content://media --method scan_volume --arg external_primary >/dev/null 2>&1 || true
# The one from the test above would take the picture.
adb uninstall com.harrbor.harrbor_app >/dev/null 2>&1 || true
flutter test integration_test/android/share_test.dart -d emulator-5554 > /tmp/share.log 2>&1 &
run=$!
sent=""
while kill -0 $run 2>/dev/null; do
  sleep 3
  # A test's own words do not reach the phone's log, so wait for its window.
  focus=$(adb shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -d '\r' || true)
  if [ -z "$sent" ] && [[ "$focus" == *harrbor_app/* ]]; then
    sleep 12
    id=$(adb shell content query --uri content://media/external/images/media --projection _id:_display_name | grep harrbor_share.png | grep -o '_id=[0-9]*' | cut -d= -f2 | tail -1 || true)
    [ -n "$id" ] || { echo "The picture is not in the gallery yet: $focus"; continue; }
    [ "$(adb shell cmd package query-activities --brief -a android.intent.action.SEND -t image/png | grep -c com.harrbor || true)" -gt 0 ] || { echo "Harrbor is not in the share menu"; kill $run; exit 1; }
    # Apps pass the permission along by themselves; this command only for -d.
    adb shell am start -a android.intent.action.SEND -t image/png --grant-read-uri-permission \
      -d "content://media/external/images/media/$id" \
      --eu android.intent.extra.STREAM "content://media/external/images/media/$id" \
      -n com.harrbor.harrbor_app/.ShareActivity
    sent=1
  fi
done
wait $run || { tail -40 /tmp/share.log; echo "last seen: ${focus:-}"; adb logcat -d | grep -i 'HarrborShare\|AndroidRuntime\|MediaProvider\|Permission' | tail -30 || true; exit 1; }
tail -3 /tmp/share.log
echo "A shared picture arrives in Harrbor."
