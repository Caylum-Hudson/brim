#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="$ROOT/local-build"
destination="${STUDIO_APP_PATH:-$ROOT/../Brim.app}"
if [[ "$destination" != *.app || "$destination" == ".app" ]]; then
  echo "STUDIO_APP_PATH must end with .app: $destination" >&2
  exit 1
fi
if [[ -e "$destination" ]] && [[ -L "$destination" || ! -f "$destination/Contents/MacOS/Brim" ||
    "$(plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist" 2>/dev/null)" != nz.caylum.touchbarstudio ]]; then
  echo "Unexpected bundle at $destination" >&2
  exit 1
fi
mkdir -p "$(dirname "$destination")"
stage=$(mktemp -d "$(dirname "$destination")/.studio-build.XXXXXX")
APP="$stage/Brim.app"
cleanup() {
  if [[ -e "$stage/previous.app" && ! -e "$destination" ]]; then
    mv "$stage/previous.app" "$destination" || return
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
flags=(-O)
if [[ "${STUDIO_SELF_TEST:-0}" == 1 ]]; then flags=(-D STUDIO_SELF_TEST); fi
mkdir -p "$OUT/module-cache" "$APP/Contents/MacOS" "$APP/Contents/Resources"
SDK=$(xcrun --show-sdk-path)
architectures=()
if [[ "${STUDIO_UNIVERSAL:-0}" == 1 ]]; then
  architectures=(arm64 x86_64)
else
  architectures=("$(uname -m)")
fi
swift_sources=()
while IFS= read -r -d '' file; do swift_sources+=("$file"); done < <(find mtmr-src/MTMR -name '*.swift' -not -path '*/WebApp/*' -print0 | LC_ALL=C sort -z)
binaries=()
for arch in "${architectures[@]}"; do
  echo "Compiling $arch for macOS 13+"
  target="$arch-apple-macosx13.0"
  objects=()
  directory="$OUT/objects/$arch"
  mkdir -p "$directory"
  # Only the Objective-C bridges are used. Do not link stale objects from previous builds.
  for src in mtmr-src/MTMR/CBridge/*.m; do
    object="$directory/$(basename "$src").o"
    clang -target "$target" -O2 -Wno-deprecated-declarations -fmodules -fmodules-cache-path="$OUT/module-cache" -isysroot "$SDK" -fobjc-arc -c "$src" -o "$object"
    objects+=("$object")
  done
  swiftc "${flags[@]}" -target "$target" -sdk "$SDK" -swift-version 5 -module-cache-path "$OUT/module-cache" \
    -import-objc-header mtmr-src/MTMR/CBridge/TouchBarPrivateApi-Bridging.h \
    -F "$SDK/System/Library/PrivateFrameworks" -framework Cocoa -framework WebKit -framework Carbon \
    -framework IOKit -framework DFRFoundation -framework MultitouchSupport \
    -framework CoreBrightness -framework Vision -framework PDFKit -framework CoreAudio \
    -framework AudioToolbox -framework AVFoundation -framework EventKit -framework CoreMediaIO "${objects[@]}" "${swift_sources[@]}" -o "$directory/Brim" \
    2> "$OUT/compiler-$arch.log" || { tail -60 "$OUT/compiler-$arch.log" >&2; exit 1; }
  binaries+=("$directory/Brim")
done
lipo -create "${binaries[@]}" -output "$APP/Contents/MacOS/Brim"
"${NODE_EXECUTABLE:-$(command -v node)}" local-build/stage-webapp.mjs dist "$APP/Contents/Resources/WebApp"
python3 - "$APP" <<'PY'
import json,plistlib,sys
from pathlib import Path
app=Path(sys.argv[1])
version=json.loads(Path('package.json').read_text())['version']
info=plistlib.loads(Path('mtmr-src/MTMR/Info.plist').read_bytes())
if info['CFBundleShortVersionString'] != version:
 raise SystemExit('Version mismatch. Run npm run version:set -- ' + version)
import shutil
for folder in sorted(Path('mtmr-src/MTMR/Assets.xcassets').glob('*.imageset')):
 for image in sorted(folder.iterdir()):
  if image.suffix.lower() in ['.png','.pdf']:
   shutil.copy2(image,app/'Contents/Resources'/(folder.stem+image.suffix))
   break
info['CFBundleIconFile']='AppIcon'
import struct
chunks=[]
for tag,size in [('icp4',16),('icp5',32),('icp6',64),('ic07',128),('ic08',256),('ic09',512),('ic10',1024)]:
 data=Path(f'mtmr-src/MTMR/Assets.xcassets/AppIcon.appiconset/logo-{size}.png').read_bytes()
 chunks.append(tag.encode()+struct.pack('>I',len(data)+8)+data)
body=b''.join(chunks)
(app/'Contents/Resources/AppIcon.icns').write_bytes(b'icns'+struct.pack('>I',len(body)+8)+body)
(app/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
PY
cp src/data/palettes.json "$APP/Contents/Resources/palettes.json"
cp mtmr-src/LICENSE "$APP/Contents/Resources/MTMR-LICENSE.txt"
python3 scripts/bundle-notices.py "$APP/Contents/Resources/Third-party notices.txt"
# A reusable certificate preserves identity across updates; default local builds are ad-hoc.
identity="${STUDIO_SIGNING_IDENTITY:--}"
options=(--options runtime --entitlements mtmr-src/MTMR/MTMR.entitlements)
if [[ "$identity" != - ]]; then options+=(--timestamp); fi
codesign --force "${options[@]}" --sign "$identity" "$APP"
codesign --verify --strict "$APP"
if [[ -e "$destination" ]]; then mv "$destination" "$stage/previous.app"; fi
mv "$APP" "$destination"
echo "$destination"
