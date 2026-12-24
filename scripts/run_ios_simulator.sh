#!/usr/bin/env bash
# 在一台 iPhone 模拟器中启动 NeuG Gallery。可选参数是要导入系统相册的文件。
set -euo pipefail
if [[ "${1:-}" == --help ]]; then
  echo '用法：bash scripts/run_ios_simulator.sh [照片.jpg ...]。可用 IOS_SIMULATOR_UDID 指定模拟器。'
  exit 0
fi
for photo in "$@"; do
  [[ -f "$photo" ]] || { echo "找不到照片：$photo" >&2; exit 1; }
done
aves="$(cd "$(dirname "$0")/.." && pwd)"
neug="${NEUG_ROOT:-$aves/../neug}"
export NEUG_DART_SDK="$aves/../neug-dart"
[[ -f "$NEUG_DART_SDK/pubspec.yaml" ]] || { echo '请按 docs/NEUG_STORAGE.md 准备 NeuG Dart SDK。' >&2; exit 1; }
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
xcrun --find simctl >/dev/null || { echo '请安装完整 Xcode 和 iOS Simulator 组件。' >&2; exit 1; }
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
    raise SystemExit("没有可用的 iOS 运行时。请先运行 xcodebuild -downloadPlatform iOS。")
runtimes.sort(key=lambda r: tuple(map(int, r["version"].split("."))), reverse=True)
devices = [d for r in runtimes for d in data["devices"].get(r["identifier"], [])
           if d["isAvailable"] and ".iPhone-" in d.get("deviceTypeIdentifier", "")]
if devices:
    print(next((d for d in devices if d["state"] == "Booted"), devices[0])["udid"])
else:
    runtime = runtimes[0]
    phone = next((d for d in runtime.get("supportedDeviceTypes", []) if ".iPhone-" in d["identifier"]), None)
    if not phone:
        raise SystemExit("未找到兼容的 iPhone 机型。请在 Xcode 中创建 iPhone 模拟器。")
    subprocess.run(["xcrun", "simctl", "create", "NeuG Gallery iPhone", phone["identifier"], runtime["identifier"]], check=True)
PY
)"
fi
if [[ ! -f "$NEUG_DART_SDK/native/ios_arm64_simulator/libneug.dylib" ]]; then
  [[ -f "$neug/scripts/build_ios.sh" ]] || { echo '请下载含 iOS 模拟器原生库的 NeuG Dart SDK，或设置 NEUG_ROOT。' >&2; exit 1; }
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
