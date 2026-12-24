#!/usr/bin/env bash
# Use a separate simulator. This test assigns names and labels in the app's local database.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -lt 1 ]]; then
  echo "Usage: bash scripts/test_ios_gallery.sh group.jpg [other-photo.jpg ...]" >&2
  exit 1
fi
for photo in "$@"; do
  [[ -f "$photo" ]] || { echo "Photo not found: $photo" >&2; exit 1; }
done
./flutterw build ios --debug --simulator --dart-define=GALLERY_TEST_LIBRARY=true -t test_driver/ios_gallery.dart
udid="$(python3 - <<'PY'
import json, subprocess
runtimes = json.loads(subprocess.check_output(['xcrun','simctl','list','runtimes','--json']))['runtimes']
for runtime in sorted(runtimes, key=lambda r: [int(part) for part in r['version'].split('.')], reverse=True):
    if not runtime['isAvailable'] or '.iOS-' not in runtime['identifier']:
        continue
    phone = next((d['identifier'] for d in runtime['supportedDeviceTypes'] if '.iPhone-' in d['identifier']), None)
    if phone:
        subprocess.run(['xcrun','simctl','create','NeuG Gallery Test',phone,runtime['identifier']], check=True)
        break
else:
    raise SystemExit('Install an iOS Simulator runtime in Xcode first.')
PY
)"
[[ "$udid" =~ ^[0-9a-fA-F-]{36}$ ]] || exit 1
trap 'xcrun simctl delete "$udid"' EXIT
xcrun simctl bootstatus "$udid" -b
xcrun simctl addmedia "$udid" "$@"
bundle=org.neug.gallery
xcrun simctl install "$udid" build/ios/iphonesimulator/Runner.app
xcrun simctl privacy "$udid" grant photos "$bundle"
data="$(xcrun simctl get_app_container "$udid" "$bundle" data)"
xcrun simctl launch "$udid" "$bundle" --enable-dart-profiling --enable-checked-mode --verify-entry-points
for i in {1..60}; do
  if [[ -s "$data/tmp/gallery.vm" ]]; then
    export VM_SERVICE_URL
    VM_SERVICE_URL="$(cat "$data/tmp/gallery.vm")"
    dart --packages=.dart_tool/package_config.json test_driver/ios_gallery_test.dart
    exit 0
  fi
  sleep 1
done
echo 'Timed out waiting for the Flutter test service.' >&2
exit 1
