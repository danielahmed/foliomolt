#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-../Page Foundry.app}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -parse-as-library -O -target arm64-apple-macos14.0 Granite.swift -o "$app/Contents/MacOS/Granite"
cp -X Granite.icns engine.py setup_engine.py requirements.txt "$app/Contents/Resources/"
cp -X Info.plist "$app/Contents/"
if [[ -d Licenses ]]; then
  ditto --norsrc Licenses "$app/Contents/Resources/Licenses"
fi
xattr -d com.apple.FinderInfo "$app" 2>/dev/null || true
if [[ -n "${APP_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$APP_IDENTITY" "$app"
else
  codesign --force --sign - "$app"
fi
