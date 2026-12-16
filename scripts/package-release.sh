#!/bin/bash
# Package the existing universal Release build without changing its signature.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/DerivedData/Build/Products/Release/OpenAirBattery.app"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
if [[ -n "${GITHUB_REF_NAME:-}" && "${GITHUB_REF_TYPE:-}" == "tag" && "$GITHUB_REF_NAME" != "v$VERSION" ]]; then
  echo "Tag $GITHUB_REF_NAME does not match app version $VERSION" >&2
  exit 1
fi
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP"
python3 - "$APP" <<'PY'
from pathlib import Path
import subprocess
import sys

app = Path(sys.argv[1])
checked = 0
for path in app.rglob('*'):
    if not path.is_file() or path.is_symlink():
        continue
    description = subprocess.check_output(['/usr/bin/file', '-b', str(path)], text=True)
    if 'Mach-O' not in description:
        continue
    architectures = subprocess.check_output(['/usr/bin/lipo', '-archs', str(path)], text=True).split()
    if not {'arm64', 'x86_64'}.issubset(architectures):
        raise SystemExit(f'Missing universal architecture in {path}: {architectures}')
    checked += 1
if checked == 0:
    raise SystemExit('No Mach-O binaries found in app bundle')
print(f'Validated {checked} universal Mach-O binaries')
PY

OUTPUT="build/release"
mkdir -p "$OUTPUT"
ARCHIVE="OpenAirBattery-$VERSION-universal.zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUTPUT/$ARCHIVE"
cp LICENSE "$OUTPUT/LICENSE.txt"
COMMIT=$(git rev-parse HEAD)
printf 'OpenAirBattery %s\nSource commit %s\nhttps://github.com/wm1634208243/OpenAirBattery/tree/%s\nLicense GNU AGPL v3.0\nAd-hoc signed CI builds are not notarized by Apple.\n' \
  "$VERSION" "$COMMIT" "$COMMIT" > "$OUTPUT/SOURCE.txt"
(cd "$OUTPUT" && /usr/bin/shasum -a 256 "$ARCHIVE" LICENSE.txt SOURCE.txt > SHA256SUMS.txt)
echo "Packaged $OUTPUT/$ARCHIVE"
