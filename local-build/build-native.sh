#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
OUT="$ROOT/local-build"
APP="${STUDIO_APP_PATH:-$ROOT/../Touch Bar Studio.app}"
mkdir -p "$OUT/module-cache" "$APP/Contents/MacOS" "$APP/Contents/Resources"
SDK=$(xcrun --show-sdk-path)
architectures=()
if [[ "${STUDIO_UNIVERSAL:-0}" == 1 ]]; then
  architectures=(arm64 x86_64)
else
  architectures=("$(uname -m)")
fi
swift_sources=()
while IFS= read -r -d '' file; do swift_sources+=("$file"); done < <(find mtmr-src/MTMR -name '*.swift' -not -path '*/WebApp/*' -print0)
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
    clang -target "$target" -w -fmodules -fmodules-cache-path="$OUT/module-cache" -isysroot "$SDK" -fobjc-arc -c "$src" -o "$object"
    objects+=("$object")
  done
  swiftc -target "$target" -sdk "$SDK" -swift-version 5 -module-cache-path "$OUT/module-cache" \
    -import-objc-header mtmr-src/MTMR/CBridge/TouchBarPrivateApi-Bridging.h \
    -F "$SDK/System/Library/PrivateFrameworks" -framework Cocoa -framework WebKit -framework Carbon \
    -framework IOKit -framework DFRFoundation -framework MultitouchSupport -framework CoreDisplay \
    -framework CoreBrightness "${objects[@]}" "${swift_sources[@]}" -o "$directory/TouchBarStudio" \
    2> "$OUT/compiler.log" || { tail -60 "$OUT/compiler.log" >&2; exit 1; }
  binaries+=("$directory/TouchBarStudio")
done
lipo -create "${binaries[@]}" -output "$APP/Contents/MacOS/TouchBarStudio"
"${NODE_EXECUTABLE:-$(command -v node)}" local-build/stage-webapp.mjs dist "$APP/Contents/Resources/WebApp"
cp mtmr-src/MTMR/defaultPreset.json "$APP/Contents/Resources/"
find mtmr-src/MTMR/Assets.xcassets -type f \( -name '*.png' -o -name '*.pdf' \) -exec cp {} "$APP/Contents/Resources/" \;
python3 - "$APP" <<'PY'
import json,plistlib,sys
from pathlib import Path
app=Path(sys.argv[1])
version=json.loads(Path('package.json').read_text())['version']
source_info=plistlib.loads(Path('mtmr-src/MTMR/Info.plist').read_bytes())
if source_info['CFBundleShortVersionString'] != version:
 raise SystemExit('Version mismatch. Run npm run version:set -- ' + version)
info=dict(CFBundleExecutable='TouchBarStudio',CFBundleIdentifier='nz.caylum.touchbarstudio',CFBundleName='Touch Bar Studio',CFBundleVersion=source_info['CFBundleVersion'],CFBundleShortVersionString=version,CFBundlePackageType='APPL',LSMinimumSystemVersion='13.0',NSHighResolutionCapable=True,NSAppleEventsUsageDescription='User-configured controls can send commands to other apps.',NSCalendarsUsageDescription='Optional calendar widget.',NSLocationWhenInUseUsageDescription='Optional weather widget.')
import shutil
for folder in Path('mtmr-src/MTMR/Assets.xcassets').glob('*.imageset'):
 for image in folder.iterdir():
  if image.suffix.lower() in ['.png','.pdf']:
   shutil.copy2(image,app/'Contents/Resources'/(folder.stem+image.suffix))
   break
info['CFBundleIconFile']='AppIcon'
iconset=Path('local-build/AppIcon.iconset'); iconset.mkdir(exist_ok=True)
for size in [16,32,128,256,512]:
 for scale in [1,2]:
  image=Path(f'mtmr-src/MTMR/Assets.xcassets/AppIcon.appiconset/logo-{size*scale}.png')
  if image.exists(): shutil.copy2(image,iconset/f'icon_{size}x{size}{"@2x" if scale==2 else ""}.png')
import struct
chunks=[]
for tag,size in [('icp4',16),('icp5',32),('icp6',64),('ic07',128),('ic08',256),('ic09',512),('ic10',1024)]:
 data=Path(f'mtmr-src/MTMR/Assets.xcassets/AppIcon.appiconset/logo-{size}.png').read_bytes()
 chunks.append(tag.encode()+struct.pack('>I',len(data)+8)+data)
body=b''.join(chunks)
(app/'Contents/Resources/AppIcon.icns').write_bytes(b'icns'+struct.pack('>I',len(body)+8)+body)
(app/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
PY
cp mtmr-src/LICENSE "$APP/Contents/Resources/MTMR-LICENSE.txt"
python3 scripts/bundle-notices.py "$APP/Contents/Resources/Third-party notices.txt"
# A reusable certificate preserves identity across updates; default local builds are ad-hoc.
codesign --force --deep --sign "${STUDIO_SIGNING_IDENTITY:--}" "$APP"
echo "$APP"
