#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v flutter >/dev/null 2>&1 && [[ -d "$HOME/development/flutter/bin" ]]; then
  export PATH="$HOME/development/flutter/bin:$PATH"
fi

ARCH="$(uname -m)"
OUT_DIR="build/distribution"
WORK_DIR="$OUT_DIR/work"
ARCHIVE_PATH="$WORK_DIR/GuitarMelody.xcarchive"
EXPORT_PLIST="$WORK_DIR/ExportOptionsDeveloperIDUpload.plist"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

echo "==> Syncing Flutter Release configuration..."
flutter build macos --config-only --release

echo "==> 1/4 Building Release archive with Hardened Runtime..."
xcodebuild archive -quiet \
  -workspace macos/Runner.xcworkspace \
  -scheme Runner \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE_PATH" \
  ENABLE_HARDENED_RUNTIME=YES

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleShortVersionString' "$ARCHIVE_PATH/Info.plist")"
BUILD_NUM="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleVersion' "$ARCHIVE_PATH/Info.plist")"
TEAM_ID="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:Team' "$ARCHIVE_PATH/Info.plist")"

cat > "$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>destination</key>
	<string>upload</string>
	<key>method</key>
	<string>developer-id</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>${TEAM_ID}</string>
</dict>
</plist>
EOF

echo "==> 2/4 Signing with Developer ID and uploading to Apple Notary Service..."
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportOptionsPlist "$EXPORT_PLIST" \
  -exportPath "$WORK_DIR/export" \
  -allowProvisioningUpdates

SUBMISSION_APP="$(find "$ARCHIVE_PATH/Submissions" -maxdepth 2 -name 'GuitarMelody.app' -print -quit)"
if [[ -z "$SUBMISSION_APP" ]]; then
  echo "error: Could not locate Developer ID signed GuitarMelody.app in $ARCHIVE_PATH/Submissions" >&2
  exit 1
fi

rm -rf "$OUT_DIR/GuitarMelody.app"
ditto "$SUBMISSION_APP" "$OUT_DIR/GuitarMelody.app"

echo "==> 3/4 Waiting for Apple Notary Service ticket and stapling..."
ATTEMPTS=0
until xcrun stapler staple "$OUT_DIR/GuitarMelody.app" >/dev/null 2>&1; do
  ATTEMPTS=$((ATTEMPTS + 1))
  if [[ "$ATTEMPTS" -ge 30 ]]; then
    echo "error: Timed out waiting for Apple notarization ticket after 30 attempts." >&2
    xcrun stapler staple -v "$OUT_DIR/GuitarMelody.app" >&2 || true
    exit 1
  fi
  sleep 15
done

ZIP_PATH="$OUT_DIR/GuitarMelody-${VERSION}-build.${BUILD_NUM}-macOS-${ARCH}.zip"
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$OUT_DIR/GuitarMelody.app" "$ZIP_PATH"

echo "==> 4/4 Verifying notarized package..."
xcrun stapler validate "$OUT_DIR/GuitarMelody.app"
codesign --verify --deep --strict --verbose=2 "$OUT_DIR/GuitarMelody.app"
spctl -a -vvv -t exec "$OUT_DIR/GuitarMelody.app"
rm -rf "$WORK_DIR"

echo "Done: $ZIP_PATH"
