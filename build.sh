#!/bin/bash
# Tests the logic, then builds and signs build/WheelScroll.app.
# With --install, moves it to /Applications and relaunches it.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/WheelScroll.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"

swiftc -O Sources/Core.swift Tests/main.swift -o build/tests & TESTS=$!
swiftc -O Sources/*.swift -o "$APP/Contents/MacOS/WheelScroll" & MAIN=$!
swiftc Sources/Glyph.swift Icon/main.swift -o build/icon
./build/icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
wait $TESTS; wait $MAIN
./build/tests | tail -1
cp build/AppIcon.icns "$APP/Contents/Resources/"

# A stable identity keeps the Accessibility permission across rebuilds.
IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP" 2>/dev/null
codesign --verify --strict "$APP" && echo "built and signed: $APP"

if [ "${1:-}" = "--install" ]; then
  pkill -x WheelScroll || true
  while pgrep -x WheelScroll >/dev/null; do sleep 0.2; done
  ditto "$APP" /Applications/WheelScroll.app
  # One copy only, so macOS never opens or registers the wrong one.
  rm -rf "$APP"
  open /Applications/WheelScroll.app
  echo "installed: /Applications/WheelScroll.app"
fi
