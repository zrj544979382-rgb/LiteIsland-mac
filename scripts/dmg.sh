#!/bin/zsh
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
app="$root/.build/LiteIsland.app"
codesign --verify --deep --strict "$app"
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
image="$root/.build/LiteIsland-$version-arm64.dmg"
if [[ -e "$image" ]]; then
  print -u2 "Move the existing DMG first: $image"
  exit 1
fi
stage="$(mktemp -d "$root/.build/dmg.XXXXXXXX")"
trap 'if [[ "$stage" == "$root"/.build/dmg.???????? ]]; then /bin/rm -rf -- "$stage"; fi' EXIT
ditto "$app" "$stage/LiteIsland.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname LiteIsland -srcfolder "$stage" -fs HFS+ -format UDZO -nospotlight "$image"
hdiutil verify "$image"
shasum -a 256 "$image"
