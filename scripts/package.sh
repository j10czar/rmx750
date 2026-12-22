#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product RMX750
bin=$(swift build -c release --show-bin-path)
app=dist/RMX750.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/RMX750" "$app/Contents/MacOS/RMX750"
cp Info.plist "$app/Contents/"
mkdir -p .build/RMX750.iconset
swift scripts/Icon.swift .build/RMX750.iconset
iconutil -c icns .build/RMX750.iconset -o "$app/Contents/Resources/RMX750.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
