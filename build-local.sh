#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -z "${STUDIO_APP_PATH:-}" ]] && pgrep -x TouchBarStudio >/dev/null 2>&1; then
 echo 'Close Touch Bar Studio before rebuilding.' >&2
 exit 1
fi
export NODE_EXECUTABLE="${NODE_EXECUTABLE:-$(command -v node || true)}"
if [[ ! -x "$NODE_EXECUTABLE" || ! -x "$(command -v npm || true)" || ! -d node_modules ]]; then
  echo 'Install Node.js/npm and run npm ci --ignore-scripts first.' >&2
  exit 1
fi
npm run lint
npm test
npm run build
checks=$(mktemp -d "$PWD/local-build/package.XXXXXX")
trap 'rm -rf "$checks"' EXIT
test_app="$checks/Checks.app"
STUDIO_APP_PATH="$test_app" STUDIO_SELF_TEST=1 STUDIO_UNIVERSAL=0 STUDIO_SIGNING_IDENTITY=- ./local-build/build-native.sh
"$test_app/Contents/MacOS/TouchBarStudio" --self-test
"$test_app/Contents/MacOS/TouchBarStudio" --native-slider-self-test
"$test_app/Contents/MacOS/TouchBarStudio" --editor-self-test
"$test_app/Contents/MacOS/TouchBarStudio" --control-self-test local-build/control-fixtures.generated.json
STUDIO_SELF_TEST=0 ./local-build/build-native.sh
