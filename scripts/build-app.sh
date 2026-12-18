#!/bin/bash
# Builds build/Sidetuck.app.
#   --verify   launch it briefly against a throwaway data folder, check it stays up, and print its memory use
#   --install  copy it to /Applications and launch it
set -euo pipefail
cd "$(dirname "$0")/.."

VERIFY=0 INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --verify) VERIFY=1 ;;
    --install) INSTALL=1 ;;
    *) echo "Unknown option: $arg (use --verify, --install)" >&2; exit 2 ;;
  esac
done

VERSION=1.1.0
APP="$PWD/build/Sidetuck.app"

echo "▸ Compiling (release)"
swift build -c release --product Sidetuck
BIN="$(swift build -c release --show-bin-path)/Sidetuck"

if [[ Resources/AppIcon.svg -nt Resources/AppIcon.icns ]]; then
  echo "▸ Drawing icon"
  mkdir -p build
  swift scripts/make-icon.swift Resources/AppIcon.svg build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi

echo "▸ Packaging"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Sidetuck"
strip -x "$APP/Contents/MacOS/Sidetuck" 2>/dev/null
cp Resources/AppIcon.icns Resources/MenuBarIcon.svg "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Sidetuck</string>
  <key>CFBundleDisplayName</key><string>Sidetuck</string>
  <key>CFBundleIdentifier</key><string>app.sidetuck.Sidetuck</string>
  <key>CFBundleExecutable</key><string>Sidetuck</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plutil -lint -s "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "✓ $APP ($(du -sh "$APP" | cut -f1 | xargs))"

if (( VERIFY )); then
  echo "▸ Verifying"
  DATA="$(mktemp -d)"
  measure() {
    kill -0 "$PID" 2>/dev/null || { echo "✗ Crashed or quit ($1)" >&2; exit 1; }
    local rss phys
    rss=$(ps -o rss= -p "$PID")
    phys=$(footprint -p "$PID" 2>/dev/null | awk '/Footprint:/ {for (i=1;i<=NF;i++) if ($i=="Footprint:") print $(i+1), $(i+2); exit}')
    printf '  %-16s RSS %5.1f MB   footprint %s   CPU time %s\n' "$1" "$(echo "$rss/1024" | bc -l)" "${phys:-n/a}" "$(ps -o cputime= -p "$PID" | xargs)"
  }
  for mode in tucked open; do
    args=(); [[ $mode == open ]] && args=(--open)
    SIDETUCK_DATA_DIR="$DATA" "$APP/Contents/MacOS/Sidetuck" ${args[@]+"${args[@]}"} &
    PID=$!
    trap 'kill "$PID" 2>/dev/null || true; rm -rf "$DATA"' EXIT
    sleep 4; measure "$mode, 4s"
    sleep 6; measure "$mode, 10s"
    kill "$PID"; wait "$PID" || { echo "✗ Did not quit cleanly" >&2; exit 1; }
  done
  echo "✓ Stayed up and quit cleanly"
fi

if (( INSTALL )); then
  echo "▸ Installing to /Applications"
  pkill -x Sidetuck 2>/dev/null && sleep 1 || true
  rm -rf /Applications/Sidetuck.app
  ditto "$APP" /Applications/Sidetuck.app
  open /Applications/Sidetuck.app
  echo "✓ Installed and launched"
fi
