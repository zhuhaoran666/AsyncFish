#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="$PWD/.build/AsyncFish.app"
iconset="$PWD/.build/AsyncFish.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$iconset"
install -m 755 "$bin/AsyncFish" "$app/Contents/MacOS/AsyncFish"
cp Packaging/Info.plist "$app/Contents/"
swift Packaging/Icon.swift "$iconset"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AsyncFish.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf '已生成 %s\n' "$app"
