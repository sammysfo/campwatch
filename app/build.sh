#!/bin/zsh
# Build Campwatch.app and install it in /Applications. Needs only the Xcode command line tools.
# Usage: app/build.sh          build and install
#        app/build.sh test     run the tests
set -euo pipefail
cd "${0:A:h}"
mkdir -p build
swift=(xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0")

if [[ "${1:-}" == test ]]; then
  $swift Sources/{Core,Email}.swift Tests/main.swift -o build/tests
  exec build/tests
fi

app=build/Campwatch.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Draw the icon while the app compiles
{ xcrun swift icon.swift build/AppIcon.iconset &&
  iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns" } &
icon=$!
$swift -O -parse-as-library Sources/*.swift -o "$app/Contents/MacOS/Campwatch"
wait $icon
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.sammysfo.campwatch</string>
  <key>CFBundleName</key><string>Campwatch</string>
  <key>CFBundleExecutable</key><string>Campwatch</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>3.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"

if pgrep -xq Campwatch; then
  echo "Campwatch is running. Quit it from the menu bar, then run this again." >&2
  exit 1
fi
rm -rf /Applications/Campwatch.app
ditto "$app" /Applications/Campwatch.app
echo "Installed /Applications/Campwatch.app"
