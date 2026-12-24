#!/usr/bin/env bash
# Run NeuG Gallery on an iPhone simulator. Optional paths point to photos to import.
set -euo pipefail
if [[ "${1:-}" == --help ]]; then
  echo 'Usage: bash scripts/run_ios_simulator.sh [photo.jpg ...]. Set IOS_SIMULATOR_UDID to select a simulator.'
  exit 0
fi
for photo in "$@"; do
  [[ -f "$photo" ]] || { echo "Photo not found: $photo" >&2; exit 1; }
done
aves="$(cd "$(dirname "$0")/.." && pwd)"
neug="${NEUG_ROOT:-$aves/../neug}"
export NEUG_DART_SDK="$aves/../neug-dart"
[[ -f "$NEUG_DART_SDK/pubspec.yaml" ]] || { echo 'Run bash scripts/setup_neug.sh to install the NeuG Dart SDK. See docs/NEUG_STORAGE.md for details.' >&2; exit 1; }
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
xcrun --find simctl >/dev/null || { echo 'Install Xcode and an iOS Simulator runtime.' >&2; exit 1; }
udid="${IOS_SIMULATOR_UDID:-}"
if [[ -z "$udid" ]]; then
  udid="$(python3 - <<'PY'
import json
import subprocess

def inventory():
    return json.loads(subprocess.check_output(["xcrun", "simctl", "list", "--json"]))

data = inventory()
runtimes = [r for r in data["runtimes"] if r["isAvailable"] and ".iOS-" in r["identifier"]]
if not runtimes:
    raise SystemExit("No iOS runtime is available. Run xcodebuild -downloadPlatform iOS first.")
runtimes.sort(key=lambda r: tuple(map(int, r["version"].split("."))), reverse=True)
devices = [d for r in runtimes for d in data["devices"].get(r["identifier"], [])
           if d["isAvailable"] and ".iPhone-" in d.get("deviceTypeIdentifier", "")]
if devices:
    print(next((d for d in devices if d["state"] == "Booted"), devices[0])["udid"])
else:
    runtime = runtimes[0]
    phone = next((d for d in runtime.get("supportedDeviceTypes", []) if ".iPhone-" in d["identifier"]), None)
    if not phone:
        raise SystemExit("No compatible iPhone model found. Create an iPhone simulator in Xcode.")
    subprocess.run(["xcrun", "simctl", "create", "NeuG Gallery iPhone", phone["identifier"], runtime["identifier"]], check=True)
PY
)"
fi
if [[ ! -f "$NEUG_DART_SDK/native/ios_arm64_simulator/libneug.dylib" ]]; then
  [[ -f "$neug/scripts/build_ios.sh" ]] || { echo 'Install the NeuG Dart SDK with the iOS simulator library or set NEUG_ROOT to your NeuG source directory.' >&2; exit 1; }
  bash "$neug/scripts/build_ios.sh" simulator
fi
xcrun simctl bootstatus "$udid" -b
simulator_app="${DEVELOPER_DIR:-$(xcode-select -p)}/Applications/Simulator.app"
device_hub="${DEVELOPER_DIR:-$(xcode-select -p)}/../Applications/DeviceHub.app"
if [[ -d "$device_hub" ]]; then
  open -a "$device_hub"
elif [[ -d "$simulator_app" ]]; then
  open -a "$simulator_app"
fi
if (( $# )); then xcrun simctl addmedia "$udid" "$@"; fi
cd "$aves"
./flutterw pub get
./flutterw run --no-pub -t lib/main_china.dart -d "$udid"
