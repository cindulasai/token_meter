#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="dist/Token Meter.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp integrations/claude_bridge.py "$APP/Contents/Resources/claude_bridge.py"
cp integrations/quota_monitor.py "$APP/Contents/Resources/quota_monitor.py"
swiftc -O -target "$(uname -m)-apple-macosx14.0" Sources/Usage.swift Sources/Coach.swift Sources/Claude.swift Sources/LiveQuota.swift Sources/AccountView.swift Sources/Face.swift Sources/Startup.swift Sources/Samples.swift Sources/main.swift -framework AppKit -o "$APP/Contents/MacOS/TokenMeter"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TokenMeter</string>
<key>CFBundleIdentifier</key><string>com.cindulasai.TokenMeter</string>
<key>CFBundleName</key><string>Token Meter</string>
<key>CFBundleDisplayName</key><string>Token Meter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.0.0</string>
<key>CFBundleVersion</key><string>4</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Built: $PWD/$APP"
