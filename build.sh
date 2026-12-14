#!/bin/bash
set -eu
cd "$(dirname "$0")"
out=${1:-"$TMPDIR/NotePeek-build"}
app="$out/NotePeek.app/Contents"
mkdir -p "$app"/{Resources,MacOS} "$out/NotePeek.iconset"
cp Info.plist "$app/"
cp Notes.js index.html "$app/Resources/"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" main.swift -o "$app/MacOS/NotePeek"
sips -s format png Icon.svg --out "$out/icon.png" >/dev/null
for n in 16 32 128 256 512; do
 for scale in 1 2; do
 suffix=""; if [[ $scale == 2 ]]; then suffix=@2x; fi
 sips -Z $((n*scale)) "$out/icon.png" --out "$out/NotePeek.iconset/icon_${n}x${n}$suffix.png" >/dev/null
 done
done
iconutil -c icns "$out/NotePeek.iconset" -o "$app/Resources/NotePeek.icns"
xattr -cr "$out/NotePeek.app"
codesign --force --sign - "$out/NotePeek.app"
codesign --verify --strict "$out/NotePeek.app"
