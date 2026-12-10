#!/bin/bash
# Builds Harrbor inside the builder container (lib/harrbor.py starts it).  build.sh android|windows
# In:  /src (this folder, read-only), /keys (signing keys, kept on the server), /work (build folder + cache)
# Env: HB_VERSION HB_BUILD HB_DASH HB_HOSTS HB_FEED HB_ENGINE_VERSION HB_GECKOVIEW HB_AGP HB_COMPILE_SDK
#      HB_TARGET_SDK HB_CACHE_KB HB_ENGINE (kit 2.33: gecko | chromium; HB_ENGINE_VERSION is Electron's for chromium)
# Out: /work/out/Harrbor-<build>.apk  /work/out/Harrbor-Setup-<build>.exe
set -euo pipefail
what="$1"
out=/work/out; cache=/work/cache; mkdir -p "$out" "$cache"
log() { echo "[$(date +%H:%M:%S)] $*"; }
icon=/work/icon.svg; [ -f "$icon" ] || icon=/src/icon.svg
name="${HB_NAME:-Harrbor}"          # kit 2.17: the name set in Studio > Apps (letters, digits, space . _ -)
engine="${HB_ENGINE:-gecko}"        # kit 2.33: Studio > Apps > Engine

android() {
  local d=/work/android
  rm -rf "$d"; cp -r /src/android "$d"; cd "$d"
  if [ ! -s /keys/android.jks ]; then
    log "first build: making Harrbor's Android signing key (kept in /root/.server-kit/harrbor; back it up)"
    head -c 24 /dev/urandom | base64 | tr -d '/+=' > /keys/android.pass
    keytool -genkeypair -keystore /keys/android.jks -alias harrbor -keyalg RSA -keysize 4096 -validity 36500 \
      -dname "CN=Harrbor" -storepass "$(cat /keys/android.pass)" -keypass "$(cat /keys/android.pass)" >/dev/null
    chmod 600 /keys/android.jks /keys/android.pass
  fi
  local pass; pass=$(cat /keys/android.pass)
  sed -i "s|@AGP@|$HB_AGP|" build.gradle
  sed -i -e "s|@COMPILE_SDK@|$HB_COMPILE_SDK|" -e "s|@COMPILE_SDK_MINOR@|$HB_COMPILE_SDK_MINOR|" -e "s|@TARGET_SDK@|$HB_TARGET_SDK|" -e "s|@BUILD@|$HB_BUILD|" \
    -e "s|@VERSION@|$HB_VERSION|" -e "s|@DASH@|$HB_DASH|" -e "s|@HOSTS@|$HB_HOSTS|" -e "s|@FEED@|$HB_FEED|" \
    -e "s|@ENGINE@|Gecko $HB_ENGINE_VERSION|" -e "s|@GECKO@|$HB_GECKOVIEW|" -e "s|@PASS@|$pass|g" app/build.gradle
  sed -i "s|android:label=\"Harrbor\"|android:label=\"$name\"|" app/src/main/AndroidManifest.xml
  if [ "$engine" = chromium ]; then
    # kit 2.33: the Chromium screen (Android System WebView) in place of the Gecko one; no GeckoView in the app
    cp /src/android-chromium/MainActivity.java app/src/main/java/app/harrbor/MainActivity.java
    cp /src/android-chromium/Bundle.java app/src/main/java/app/harrbor/Bundle.java
    if [ "${HB_BUNDLE:-0}" = 1 ] && [ -f /work/bundle/bundle.json ]; then
      mkdir -p app/src/main/assets
      cp -r /work/bundle app/src/main/assets/bundle
      log "bundled built-in files into Android assets ($(du -sh app/src/main/assets/bundle | cut -f1))"
    fi
    sed -i -e "/org.mozilla.geckoview:geckoview/d" -e "s|'\"Gecko $HB_ENGINE_VERSION\"'|'\"Chromium (System WebView)\"'|" app/build.gradle
    sed -i '/maven.mozilla.org/d' settings.gradle
  fi
  for s in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
    mkdir -p "app/src/main/res/mipmap-${s%%:*}"
    rsvg-convert -w "${s##*:}" -h "${s##*:}" "$icon" -o "app/src/main/res/mipmap-${s%%:*}/ic_launcher.png"
  done
  if [ "$engine" = chromium ]; then log "building the Android app (Chromium: Android System WebView)"
  else log "building the Android app (Gecko $HB_ENGINE_VERSION, GeckoView $HB_GECKOVIEW)"; fi
  nice -n 10 gradle --no-daemon --console=plain -q assembleRelease
  cp app/build/outputs/apk/release/app-release.apk "$out/Harrbor-$HB_BUILD.apk"
  log "done: Harrbor-$HB_BUILD.apk ($(du -h "$out/Harrbor-$HB_BUILD.apk" | cut -f1))"
}

# kit 2.33: the Chromium engine for Windows: Electron (Chromium plus a small app runtime) with Harrbor's own shell
windows_chromium() {
  local d=/work/windows ez="$cache/electron-$HB_ENGINE_VERSION-win32-x64.zip"
  rm -rf "$d"; mkdir -p "$d/app/shell" "$d/app/core"
  if [ ! -s "$ez" ]; then
    log "downloading the Chromium engine for Windows (Electron $HB_ENGINE_VERSION)"
    curl -fsSL -o "$ez.part" "https://github.com/electron/electron/releases/download/v$HB_ENGINE_VERSION/electron-v$HB_ENGINE_VERSION-win32-x64.zip"
    mv "$ez.part" "$ez"; find "$cache" -name 'electron-*.zip' ! -name "electron-$HB_ENGINE_VERSION-win32-x64.zip" -delete
  fi
  log "unpacking the engine"
  unzip -q -o "$ez" -d "$d/app/core"
  mv "$d/app/core/electron.exe" "$d/app/core/harrbor-engine.exe"
  rm -f "$d/app/core/resources/default_app.asar"
  mkdir -p "$d/app/core/resources/app"
  local vs; vs=$(echo "$HB_VERSION" | grep -oE '^[0-9]+\.[0-9]+\.[0-9]+' || echo 1.0.0)
  sed "s|@VERSION_SEMVER@|$vs|" /src/windows-chromium/package.json > "$d/app/core/resources/app/package.json"
  sed -e "s|@VERSION@|$HB_VERSION|g" -e "s|@DASH@|$HB_DASH|g" -e "s|@HOSTS@|$HB_HOSTS|g" -e "s|@CACHE_KB@|$HB_CACHE_KB|g" -e "s|@NAME@|$name|g" \
    /src/windows-chromium/main.js > "$d/app/core/resources/app/main.js"
  cp /src/windows-chromium/preload.js "$d/app/core/resources/app/preload.js"
  cp /src/windows-chromium/bundle.js "$d/app/core/resources/app/bundle.js"
  if [ "${HB_BUNDLE:-0}" = 1 ] && [ -f /work/bundle/bundle.json ]; then
    cp -r /work/bundle "$d/app/core/resources/bundle"
    log "bundled built-in files into Windows resources ($(du -sh "$d/app/core/resources/bundle" | cut -f1))"
  fi
  python3 /src/windows/seticon.py "$d/app/core/harrbor-engine.exe" "$icon" || log "could not put Harrbor's icon into the engine"
  local vi
  vi=$(echo "$HB_VERSION" | grep -oE '^[0-9]+\.[0-9]+\.[0-9]+').$HB_BUILD
  for s in 16 24 32 48 64 128 256; do rsvg-convert -w $s -h $s "$icon" -o "$d/i$s.png"; done
  icotool -c -o "$d/harrbor.ico" "$d"/i16.png "$d"/i24.png "$d"/i32.png "$d"/i48.png "$d"/i64.png "$d"/i128.png "$d"/i256.png
  cp /src/windows/update.ps1 /src/windows/notify.ps1 /src/windows/hidden.vbs /src/windows/aumid.ps1 /src/windows/shortcuts.ps1 "$d/app/shell/"
  cp "$d/i128.png" "$d/app/shell/harrbor.png"
  cp "$d/harrbor.ico" "$d/app/shell/harrbor.ico"
  printf '{"version": "%s", "build": %s, "feed": "%s", "engine": "Chromium (Electron %s)"}\n' "$HB_VERSION" "$HB_BUILD" "$HB_FEED" "$HB_ENGINE_VERSION" > "$d/app/shell/harrbor.json"
  sed -e "s|@VERSION@|$HB_VERSION|g" -e "s|@VI_VERSION@|$vi|g" -e "s|@DASH@|$HB_DASH|g" -e "s|@NAME@|$name|g" /src/windows-chromium/launcher.nsi > "$d/launcher.nsi"
  sed -e "s|@VERSION@|$HB_VERSION|g" -e "s|@VI_VERSION@|$vi|g" -e "s|@DASH@|$HB_DASH|g" -e "s|@NAME@|$name|g" /src/windows/installer.nsi > "$d/installer.nsi"
  sed -i "s|@OUT@|app\\\\Harrbor.exe|" "$d/launcher.nsi"
  sed -i "s|@OUT@|Harrbor-Setup-$HB_BUILD.exe|" "$d/installer.nsi"
  log "making Harrbor.exe and the installer (compressing the engine: 5 to 10 minutes, the log is quiet meanwhile)"
  (cd "$d" && makensis -V2 launcher.nsi && nice -n 10 makensis -V2 installer.nsi)
  cp "$d/Harrbor-Setup-$HB_BUILD.exe" "$out/"
  log "done: Harrbor-Setup-$HB_BUILD.exe ($(du -h "$out/Harrbor-Setup-$HB_BUILD.exe" | cut -f1), Chromium engine)"
}

windows() {
  if [ "$engine" = chromium ]; then windows_chromium; return; fi
  local d=/work/windows ff="$cache/firefox-$HB_ENGINE_VERSION.exe"
  rm -rf "$d"; mkdir -p "$d/app/shell"
  if [ ! -s "$ff" ]; then
    log "downloading the Firefox $HB_ENGINE_VERSION engine for Windows"
    curl -fsSL -o "$ff.part" "https://download-installer.cdn.mozilla.net/pub/firefox/releases/$HB_ENGINE_VERSION/win64/en-US/Firefox%20Setup%20$HB_ENGINE_VERSION.exe"
    mv "$ff.part" "$ff"; find "$cache" -name 'firefox-*.exe' ! -name "firefox-$HB_ENGINE_VERSION.exe" -delete
  fi
  log "unpacking the engine"
  7z x -y -o"$d/ff" "$ff" >/dev/null
  mv "$d/ff/core" "$d/app/core"
  # kit 2.18.13: Windows takes the taskbar icon from firefox.exe itself, so Harrbor's icon goes inside it
  python3 /src/windows/seticon.py "$d/app/core/firefox.exe" "$icon" || log "could not put Harrbor's icon into the engine (the taskbar shows Firefox's)"
  local major=${HB_ENGINE_VERSION%%.*} vi
  vi=$(echo "$HB_VERSION" | grep -oE '^[0-9]+\.[0-9]+\.[0-9]+').$HB_BUILD
  mkdir -p "$d/app/core/defaults/pref" "$d/app/core/distribution" "$d/app/core/browser/chrome/icons/default"
  cp /src/windows/autoconfig.js "$d/app/core/defaults/pref/autoconfig.js"
  sed -e "s|@ENGINE_MAJOR@|$major|g" -e "s|@VERSION@|$HB_VERSION|g" -e "s|@DASH@|$HB_DASH|g" -e "s|@CACHE_KB@|$HB_CACHE_KB|g" \
    /src/windows/harrbor.cfg > "$d/app/core/harrbor.cfg"
  cat > "$d/app/core/distribution/policies.json" <<JSON
{"policies": {"DisableAppUpdate": true, "DisableTelemetry": true, "DisableFirefoxStudies": true, "DisablePocket": true,
  "DisableProfileImport": true, "DontCheckDefaultBrowser": true, "NoDefaultBookmarks": true, "DisableSetDesktopBackground": true,
  "OverrideFirstRunPage": "", "OverridePostUpdatePage": "", "DisableFirefoxAccounts": true, "PromptForDownloadLocation": false,
  "UserMessaging": {"WhatsNew": false, "ExtensionRecommendations": false, "FeatureRecommendations": false, "UrlbarInterventions": false,
                    "SkipOnboarding": true, "MoreFromMozilla": false, "FirefoxLabs": false, "Locked": true}}}
JSON
  # icons: the window and taskbar use main-window.ico; the launcher and installer use harrbor.ico
  for s in 16 24 32 48 64 128 256; do rsvg-convert -w $s -h $s "$icon" -o "$d/i$s.png"; done
  icotool -c -o "$d/harrbor.ico" "$d"/i16.png "$d"/i24.png "$d"/i32.png "$d"/i48.png "$d"/i64.png "$d"/i128.png "$d"/i256.png
  cp "$d/harrbor.ico" "$d/app/core/browser/chrome/icons/default/main-window.ico"
  cp "$d/harrbor.ico" "$d/app/core/browser/chrome/icons/default/default.ico"
  cp /src/windows/userChrome.css /src/windows/update.ps1 /src/windows/notify.ps1 /src/windows/hidden.vbs /src/windows/aumid.ps1 /src/windows/shortcuts.ps1 "$d/app/shell/"
  cp "$d/i128.png" "$d/app/shell/harrbor.png"          # the icon on Windows notifications
  cp "$d/harrbor.ico" "$d/app/shell/harrbor.ico"       # kit 2.18.10: the launcher puts it in the profile too
  printf '{"version": "%s", "build": %s, "feed": "%s", "engine": "Gecko %s"}\n' "$HB_VERSION" "$HB_BUILD" "$HB_FEED" "$HB_ENGINE_VERSION" > "$d/app/shell/harrbor.json"
  for f in launcher installer; do
    sed -e "s|@VERSION@|$HB_VERSION|g" -e "s|@VI_VERSION@|$vi|g" -e "s|@DASH@|$HB_DASH|g" -e "s|@NAME@|$name|g" /src/windows/$f.nsi > "$d/$f.nsi"
  done
  sed -i "s|@OUT@|app\\\\Harrbor.exe|" "$d/launcher.nsi"
  sed -i "s|@OUT@|Harrbor-Setup-$HB_BUILD.exe|" "$d/installer.nsi"
  log "making Harrbor.exe and the installer (compressing the engine: 5 to 10 minutes, the log is quiet meanwhile)"
  (cd "$d" && makensis -V2 launcher.nsi && nice -n 10 makensis -V2 installer.nsi)
  cp "$d/Harrbor-Setup-$HB_BUILD.exe" "$out/"
  log "done: Harrbor-Setup-$HB_BUILD.exe ($(du -h "$out/Harrbor-Setup-$HB_BUILD.exe" | cut -f1))"
}

case "$what" in
  android) android ;;
  windows) windows ;;
  *) echo "usage: build.sh android|windows"; exit 2 ;;
esac
