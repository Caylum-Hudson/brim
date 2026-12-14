#!/bin/bash
# Build in isolation so packaging never replaces an installed copy.
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d "$PWD/local-build/package.XXXXXX")
image="$stage/Touch-Bar-Studio.dmg"
mount="$stage/mount"
cleanup() {
  if mount | grep -Fq " on $mount ("; then
    hdiutil detach "$mount" || return
  fi
  [[ "$stage" == "$PWD/local-build/package."* ]] && rm -rf "$stage"
}
trap cleanup EXIT
mkdir "$stage/contents" "$mount"
export STUDIO_APP_PATH="$stage/contents/Touch Bar Studio.app"
export STUDIO_UNIVERSAL=1
./build-local.sh
ln -s /Applications "$stage/contents/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname "Touch Bar Studio" -srcfolder "$stage/contents" "$image"
hdiutil verify -quiet "$image"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$image"
test "$(readlink "$mount/Applications")" = /Applications
bundle="$mount/Touch Bar Studio.app"
codesign --verify --deep --strict "$bundle"
exe="$bundle/Contents/MacOS/TouchBarStudio"
archs=$(lipo -archs "$exe")
for cpu in arm64 x86_64; do
  [[ " $archs " == *" $cpu "* ]] || { echo "Missing $cpu" >&2; exit 1; }
  otool -arch "$cpu" -l "$exe" | awk '/minos/{print $2}' | grep -Ex '13\.0(\.0)?'
done
test -s "$bundle/Contents/Resources/WebApp/index.html"
test -s "$bundle/Contents/Resources/Third-party notices.txt"
"$exe" --control-self-test local-build/control-fixtures.generated.json
hdiutil detach -quiet "$mount"
mkdir -p local-build/release
mv "$image" local-build/release/
(cd local-build/release
shasum -a 256 Touch-Bar-Studio.dmg > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt)
