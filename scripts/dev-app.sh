#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
scripts/prepare.sh
app="BloodLight Dev.app"
identity=$(security find-identity -v -p codesigning | awk '/Developer ID Application/ && !seen++ {print $2}')
xcodebuild -quiet -project BloodLight.xcodeproj -scheme BloodLight -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/Dev -clonedSourcePackagesDirPath build/SourcePackages \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="${identity:--}" build
product="$PWD/build/Dev/Build/Products/Debug/$app"
if [[ "${1:-}" == --smoke ]]; then
  BLOODLIGHT_SMOKE=1 "$product/Contents/MacOS/BloodLight Dev"
elif [[ "${1:-}" == --capture ]]; then
  mkdir -p build/screens
  BLOODLIGHT_CAPTURE_DIR="$PWD/build/screens" "$product/Contents/MacOS/BloodLight Dev"
elif [[ "${1:-}" != --build ]]; then
  mkdir -p "$HOME/Applications"
  if pgrep -x 'BloodLight Dev' >/dev/null; then
    osascript -e 'tell application id "dev.igol.BloodLight.Dev" to quit'
  fi
  ditto "$product" "$HOME/Applications/$app"
  open "$HOME/Applications/$app"
fi
