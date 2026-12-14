#!/bin/bash
# Without signing credentials, this makes a local test image only.
set -eu
cd "$(dirname "$0")"
out=${1:-"$TMPDIR/NotePeek-build"}
./build.sh "$out"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/NotePeek.app"
ditto --norsrc "$out/NotePeek.app" "$app"
ln -s /Applications "$stage/Applications"
if [[ -n ${DEVELOPER_ID:-} ]]; then
  : "${NOTARY_PROFILE:?Provide a notarytool keychain profile}"
  codesign --force --sign "$DEVELOPER_ID" --timestamp --options runtime --entitlements Automation.entitlements "$app"
  ditto -c -k --keepParent "$app" "$out/app.zip"
  xcrun notarytool submit "$out/app.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  spctl -a -vv "$app"
fi
codesign --verify --strict --deep "$app"
image="$out/NotePeek.dmg"
hdiutil create -ov -format UDZO -volname NotePeek -srcfolder "$stage" "$image"
if [[ -n ${DEVELOPER_ID:-} ]]; then
  codesign --sign "$DEVELOPER_ID" --timestamp "$image"
  xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$image"
  xcrun stapler validate "$image"
fi
hdiutil verify "$image"
