#!/usr/bin/env python3
"""Update release metadata without creating commits, tags or releases."""
import json
import plistlib
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
if len(sys.argv) != 2 or not re.fullmatch(r'(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)', sys.argv[1]):
    raise SystemExit('Usage: python3 scripts/set-version.py MAJOR.MINOR.PATCH')
version = sys.argv[1]
package_path = root / 'package.json'
lock_path = root / 'package-lock.json'
plist_path = root / 'mtmr-src/MTMR/Info.plist'
package = json.loads(package_path.read_text())
lock = json.loads(lock_path.read_text())
info = plistlib.loads(plist_path.read_bytes())
previous_version = package['version']
if lock.get('version') != previous_version or lock.get('packages', {}).get('', {}).get('version') != previous_version:
    raise SystemExit('package-lock.json version does not match package.json')
if info.get('CFBundleShortVersionString') != previous_version:
    raise SystemExit('Info.plist version does not match package.json')
previous_build = int(info.get('CFBundleVersion', '0'))
package['version'] = version
lock['version'] = version
lock['packages']['']['version'] = version
info['CFBundleShortVersionString'] = version
# The shipped native build and source plist use the same build number.
info['CFBundleVersion'] = str(previous_build + (version != previous_version))
targets = (
    ('README.md', re.compile(rf'(· )v{re.escape(previous_version)}(\*\*)'), rf'\g<1>v{version}\g<2>', 1),
    ('docs/index.html', re.compile(rf'(<span class="ver">){re.escape(previous_version)}(</span>)'), rf'\g<1>{version}\g<2>', 4),
    ('docs/index.html', re.compile(rf'(Free download · )v{re.escape(previous_version)}( · )'), rf'\g<1>v{version}\g<2>', 1),
)
updates = {}
for filename, pattern, replacement, expected in targets:
    path = root / filename
    text = updates.get(path, path.read_text())
    updated, count = pattern.subn(replacement, text)
    if count != expected:
        raise SystemExit(f'Version marker mismatch in {filename} (expected {expected}, got {count})')
    updates[path] = updated
for path, text in updates.items():
    path.write_text(text)
package_path.write_text(json.dumps(package, indent=2) + '\n')
lock_path.write_text(json.dumps(lock, indent=2) + '\n')
plist_path.write_bytes(plistlib.dumps(info, sort_keys=False))
print(f'Version set to {version}. Build and verify before tagging v{version}.')
