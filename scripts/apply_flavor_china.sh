#!/bin/bash
set -euo pipefail

if [ ! -d "scripts" ]; then
  cd ..
fi

PUBSPEC_PATH="pubspec.yaml"

./flutterw clean

# BSD/macOS sed requires a backup suffix for in-place edits.
sed -i.bak 's|plugins/aves_services_.*|plugins/aves_services_amap|g' "$PUBSPEC_PATH"
sed -i.bak 's|plugins/aves_report_.*|plugins/aves_report_console|g' "$PUBSPEC_PATH"
rm -f "$PUBSPEC_PATH.bak"

./flutterw pub get
