#!/bin/bash
# Builds "Website to App.app" into build/.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
products="$(swift build -c release --show-bin-path)"
app="build/Website to App.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/WebsiteToApp" "$products/WebAppShell" "$app/Contents/MacOS/"
cp scripts/Info.plist "$app/Contents/Info.plist"

iconset="$(mktemp -d)/AppIcon.iconset"
mkdir "$iconset"
swift scripts/make-icon.swift "$iconset"
iconutil --convert icns --output "$app/Contents/Resources/AppIcon.icns" "$iconset"

codesign --force --sign - "$app/Contents/MacOS/WebAppShell"
codesign --force --sign - "$app"
echo "Built $app"
