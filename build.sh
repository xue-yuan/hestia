#!/bin/zsh
# Builds build/Hestia.app, signed for this Mac only.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product Hestia
app=build/Hestia.app
mkdir -p "$app/Contents/MacOS"
rm -f "$app/Contents/MacOS/Hestia"
cp "$(swift build -c release --show-bin-path)/Hestia" "$app/Contents/MacOS/Hestia"
cp SupportingFiles/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "$PWD/$app"
