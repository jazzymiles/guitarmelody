#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v flutter >/dev/null 2>&1 && [[ -d "$HOME/development/flutter/bin" ]]; then
  export PATH="$HOME/development/flutter/bin:$PATH"
fi

flutter pub get
flutter analyze --no-pub
flutter test --no-pub
python3 test/native/check_pitch.py
python3 test/native/check_playback.py
python3 tool/importer/check_native.py
flutter build macos --release --no-pub
