#!/bin/bash
# 编译并安装到 ~/Applications/ExtBrightness.app，然后重启它
set -euo pipefail
cd "$(dirname "$0")"

APP=~/Applications/ExtBrightness.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/ExtBrightness"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>asia.boozer.ExtBrightness</string>
<key>CFBundleName</key><string>ExtBrightness</string>
<key>CFBundleExecutable</key><string>ExtBrightness</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign -s - -f "$APP"

pkill -x ExtBrightness || true
open "$APP"
