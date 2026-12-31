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

# Another app shares a picture with Harrbor, through Android itself: a sheet
# comes over that app, and the picture reaches the server.
app=com.harrbor.harrbor_app
rm -f /tmp/share_direct
python3 ../tests/share_server.py &
server=$!
trap 'kill $server 2>/dev/null || true' EXIT
for _ in $(seq 20); do adb push /dev/null /sdcard/Pictures/.ready >/dev/null 2>&1 && break; sleep 3; done
python3 ../tests/share_server.py picture /tmp/harrbor_share.png
adb push /tmp/harrbor_share.png /sdcard/Pictures/harrbor_share.png >/dev/null
adb shell content call --uri content://media --method scan_volume --arg external_primary >/dev/null 2>&1 || true
flutter build apk --debug > /tmp/apk.log 2>&1 || { tail -40 /tmp/apk.log; exit 1; }
adb uninstall $app >/dev/null 2>&1 || true
adb install build/app/outputs/flutter-apk/app-debug.apk >/dev/null
adb shell pm grant $app android.permission.POST_NOTIFICATIONS
adb shell "run-as $app sh -c 'mkdir -p files && echo \"{\\\"base_url\\\":\\\"http://10.0.2.2:8099\\\",\\\"token\\\":\\\"test\\\"}\" > files/session.json'"
id=""
for _ in $(seq 20); do
  id=$(adb shell content query --uri content://media/external/images/media --projection _id:_display_name | grep harrbor_share.png | grep -o '_id=[0-9]*' | cut -d= -f2 | tail -1 || true)
  [ -n "$id" ] && break; sleep 3
done
[ -n "$id" ] || { echo "The picture is not in the gallery"; exit 1; }
[ "$(adb shell cmd package query-activities --brief -a android.intent.action.SEND -t image/png | grep -c com.harrbor || true)" -gt 0 ] || { echo "Harrbor is not in the share menu"; exit 1; }
focus() { adb shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | tr -d '\r' || true; }
share() {
  # Apps pass the permission along by themselves; this command only for -d.
  adb shell am start -a android.intent.action.SEND -t image/png --grant-read-uri-permission \
    -d "content://media/external/images/media/$id" \
    --eu android.intent.extra.STREAM "content://media/external/images/media/$id" \
    -n $app/.ShareActivity "$@" >/dev/null
}
trouble() {
  echo "$1; in front: $(focus)"
  adb logcat -d | grep -i 'HarrborShare\|AndroidRuntime\|flutter' | tail -30 || true
  exit 1
}
adb shell am start -a android.settings.SETTINGS >/dev/null; sleep 6
adb exec-out screencap -p > /tmp/before.png
share
for _ in $(seq 30); do sleep 2; [ -f /tmp/share_asked ] && break; done
[ -f /tmp/share_asked ] || trouble "The sheet did not ask the server"
sleep 5
adb exec-out screencap -p > /tmp/sheet.png
python3 - <<'P' || trouble "The sheet is not over the other app"
from PIL import Image, ImageChops
a, b = (Image.open(f'/tmp/{n}.png').convert('RGB') for n in ('before', 'sheet'))
w, h = a.size
def same(top, bottom):
    d = ImageChops.difference(a.crop((0, int(h*top), w, int(h*bottom))), b.crop((0, int(h*top), w, int(h*bottom)))).resize((60, 60)).convert('L')
    return sum(v < 12 for v in d.getdata()) / 3600
above, below = same(.05, .2), same(.55, .9)
print(f'sheet: above unchanged {above:.2f}, below unchanged {below:.2f}')
raise SystemExit(not (above > .9 and below < .4))
P
adb shell input keyevent BACK; sleep 3
[[ "$(focus)" != *Share*Activity* ]] || trouble "Back does not close the sheet"
# Chosen in the top row of the share menu: sent without another question, into
# the album used last time (the server only takes it with that album).
adb shell "run-as $app sh -c 'printf a1 > files/share_album'"
adb shell am start -a android.settings.SETTINGS >/dev/null; sleep 4
share --es android.intent.extra.shortcut.ID save
for _ in $(seq 30); do sleep 2; [ -f /tmp/share_got.png ] && break; done
cmp /tmp/harrbor_share.png /tmp/share_got.png || trouble "The picture did not arrive whole"
# Its notification appears by itself and ends with "Added to Photos".
told() {
  for _ in $(seq "${2:-30}"); do
    adb shell dumpsys notification --noredact 2>/dev/null | grep -q "android.title=.*$1" && return 0
    sleep 2
  done
  adb shell dumpsys notification --noredact | grep 'android.title\|android.text=' | head -20
  adb logcat -d | grep 'HarrborNews\|FATAL' -A6 | tail -30 || true
  trouble "No notification: $1"
}
told "Added to Photos"
# Pictures are left and nothing moved for hours.
told "103 pictures are not upscaled yet"
adb shell dumpsys notification --noredact | grep -q 'android.picture=Bitmap\|android.picture=.*Icon' || trouble "The notification has no preview"
front=""
# Started from a command, not from an app, Android goes back to that app or to the
# home screen. Harrbor has to be out of the way in both cases.
for _ in $(seq 15); do sleep 2; front=$(focus); [[ "$front" == *ettings* || "$front" == *auncher* ]] && break; done
[[ "$front" == *ettings* || "$front" == *auncher* ]] || trouble "Harrbor is still in the way"
# Harrbor offers those choices to Android once it has been opened.
adb shell am start -n $app/.Logo_night >/dev/null
offered=""
for _ in $(seq 15); do sleep 2; offered=$(adb shell dumpsys shortcut $app 2>/dev/null | grep -c 'Add to Photos' || true); [ "$offered" -gt 0 ] && break; done
[ "$offered" -gt 0 ] || { adb shell dumpsys shortcut $app | head -40; trouble "No place in the top row of the share menu"; }
# Once its opening is over, Harrbor looks for news now and then.
looks=""
for _ in $(seq 60); do adb shell dumpsys jobscheduler $app 2>/dev/null | grep -q '/4801' && looks=1 && break; sleep 2; done
[ -n "$looks" ] || trouble "Harrbor does not look for news"
# From the icon's own menu, the pictures are chosen first.
adb shell am start -n $app/.ShareActivity -a $app.PICK --es android.intent.extra.shortcut.ID save >/dev/null
for _ in $(seq 20); do sleep 2; [[ "$(focus)" == *hoto*icker* ]] && break; done
[[ "$(focus)" == *hoto*icker* ]] || trouble "The gallery did not open"
echo "A picture is shared from another app without leaving it."

# Automation is set to send at once: pressing Harrbor opens nothing.
touch /tmp/share_direct
# The gallery from before is closed first; it would come back with Harrbor.
for _ in 1 2 3; do [[ "$(focus)" == *hoto*icker* || "$(focus)" == *Share*Activity* ]] || break; adb shell input keyevent BACK; sleep 3; done
adb shell input keyevent HOME; sleep 2
adb shell cmd jobscheduler run -f $app 4801
for _ in $(seq 20); do adb shell run-as $app cat files/share.json 2>/dev/null | grep -q '"last"' && break; sleep 1; done
adb shell am start -a android.settings.SETTINGS >/dev/null; sleep 4
arrives() {
  for _ in $(seq 30); do [ -f /tmp/share_got.png ] && break; sleep 2; done
  cmp /tmp/harrbor_share.png /tmp/share_got.png || trouble "$1"
}
rm -f /tmp/share_got.png; adb logcat -c
share
arrives "The picture was not sent at once"
adb logcat -d | grep -q 'ShareSheetActivity' && trouble "The sheet opened"
[[ "$(focus)" == *ettings* || "$(focus)" == *auncher* ]] || trouble "Harrbor came to the front"
# Without a connection it waits, and goes along later.
rm -f /tmp/share_got.png; kill $server; sleep 1
share
told "1 picture waits"
python3 ../tests/share_server.py &
server=$!
sleep 2
adb shell cmd jobscheduler run -f $app 4803 || true
arrives "What waited was not sent"
[ -z "$(adb shell run-as $app ls files/outbox)" ] || trouble "A copy stayed on the phone"
echo "Pressing Harrbor sends at once, later when there is no connection."

# Updates come as notifications, and their buttons do them.
adb shell input keyevent HOME; sleep 2
adb shell cmd jobscheduler run -f $app 4801 || trouble "Harrbor does not look for news"
told "Harrbor 99.0.0 is ready"
told "Update for Notes"
# Presses a button in the notification shade, as a finger would.
press() {
  for _ in 1 2 3 4 5 6; do
    adb shell cmd statusbar expand-notifications; sleep 3
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || continue
    adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || continue
    at=$(python3 - "$1" "$2" <<'P'
import re, sys
import xml.etree.ElementTree as E
near, label = sys.argv[1:]
mid = lambda n: [sum(int(v) for v in p) // 2 for p in zip(*re.findall(r"(\d+),(\d+)", n.get("bounds")))]
nodes = list(E.parse("/tmp/ui.xml").iter("node"))
title = next((mid(n) for n in nodes if near in n.get("text", "")), None)
if title is None: sys.exit()
buttons = [mid(n) for n in nodes if n.get("text", "").lower() == label.lower() and mid(n)[1] > title[1]]
if buttons: print("tap", *min(buttons, key=lambda b: b[1]))
else: print("open", *title)
P
)
    case "$at" in
      tap*) adb shell input tap ${at#tap }; adb shell cmd statusbar collapse; return 0;;
      open*) set -- "$1" "$2"; read -r _ x y <<<"$at"; adb shell input swipe "$x" "$y" "$x" $((y + 500)) 400; sleep 1
             adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true;;
    esac
  done
  python3 -c "import re;print(re.findall(r'text=\"([^\"]+)\"', open('/tmp/ui.xml').read())[:40])"
  trouble "No button: $2"
}
press "Update for Notes" "Update"
told "Notes is updated"
press "Harrbor 99.0.0 is ready" "Download"
told "Harrbor 99.0.0 is downloaded"
echo "Notifications tell about pictures and updates, and their buttons work."
