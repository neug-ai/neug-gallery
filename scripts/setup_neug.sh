#!/usr/bin/env bash
# Install the released SDK next to this checkout. Never replace a developer's SDK.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
target="$root/../neug-dart"
version=0.4.1
archive="neug-dart-sdk-$version-mobile.tar.gz"
digest=a0968779bddbdbde84954c2f71ea3ab8d1c35c2a61d518646717177fb015a3e7
if [[ -e "$target" || -L "$target" ]]; then
  echo "Keeping the existing directory at $target. Check that it contains pubspec.yaml and native/."
  exit 0
fi
temp="$(mktemp -d "$root/../.gallery-sdk.XXXXXXXX")"
trap 'rm -rf "$temp"' EXIT
cd "$temp"
curl -fSL --retry 3 "https://github.com/alibaba/neug/releases/download/v$version/$archive" -o "$archive"
if command -v shasum >/dev/null; then
  echo "$digest  $archive" | shasum -a 256 -c -
else
  echo "$digest  $archive" | sha256sum -c -
fi
tar -xzf "$archive"
sdk="${archive%.tar.gz}"
test -f "$sdk/pubspec.yaml"
test -f "$sdk/native/android_arm64/libneug.so"
test -f "$sdk/native/ios_arm64_device/libneug.dylib"
test -f "$sdk/native/ios_arm64_simulator/libneug.dylib"
mv "$sdk" "$target"
echo "NeuG Dart SDK $version is ready."
