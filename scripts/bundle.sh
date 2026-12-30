#!/bin/bash
# Builds dist/Masume.app.
# Set SIGN_IDENTITY to a certificate name to keep the Accessibility permission across rebuilds.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product Masume
APP=dist/Masume.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/Masume" "$APP/Contents/MacOS/Masume"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.masume.app</string>
<key>CFBundleName</key><string>Masume</string>
<key>CFBundleExecutable</key><string>Masume</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"
echo "Created: $APP"
