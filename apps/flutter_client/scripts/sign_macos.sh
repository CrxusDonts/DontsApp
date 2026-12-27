#!/bin/bash
set -euo pipefail

notarize=false
if [[ "${1:-}" == --notarize ]]; then
  notarize=true
  shift
  : "${APPLE_ID:?}" "${APPLE_PASSWORD:?}" "${APPLE_TEAM_ID:?}"
fi
if [[ $# -ne 3 ]]; then
  echo 'Usage: sign_macos.sh [--notarize] <release .app> <new output .dmg> <Developer ID Application identity>' >&2
  exit 2
fi

source_app="$1"
output_dmg="$2"
identity="$3"
script_dir="$(cd "$(dirname "$0")" && pwd)"
entitlements="$script_dir/../macos/Runner/Release.entitlements"

if [[ ! -d "$source_app/Contents/Frameworks" || -e "$output_dmg" ]]; then
  echo 'Provide a built app and a new output path.' >&2
  exit 2
fi

notarize_and_staple() {
  xcrun notarytool submit "$1" --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" \
    --team-id "$APPLE_TEAM_ID" --wait --timeout 30m
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}

work="$(mktemp -d "${TMPDIR:-/tmp}/dontsapp-flutter-sign.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
stage="$work/image"
mkdir "$stage"
app="$stage/${source_app##*/}"
ditto "$source_app" "$app"

if [[ -e "$app/Contents/Helpers/donts-agent.app" || -L "$app/Contents/Helpers/donts-agent.app" ]]; then
  bash "$script_dir/macos_agent.sh" sign "$app" "$identity"
fi

sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/Current"
if [[ -d "$sparkle" ]]; then
  codesign --force --options runtime --timestamp --sign "$identity" "$sparkle/XPCServices/Installer.xpc"
  if [[ -d "$sparkle/XPCServices/Downloader.xpc" ]]; then
    codesign --force --options runtime --timestamp --preserve-metadata=entitlements \
      --sign "$identity" "$sparkle/XPCServices/Downloader.xpc"
  fi
  codesign --force --options runtime --timestamp --sign "$identity" "$sparkle/Autoupdate"
  codesign --force --options runtime --timestamp --sign "$identity" "$sparkle/Updater.app"
fi

while IFS= read -r -d '' component; do
  codesign --force --options runtime --timestamp --sign "$identity" "$component"
done < <(find "$app/Contents/Frameworks" -mindepth 1 -maxdepth 1 \
  \( -type d -name '*.framework' -o -type f -name '*.dylib' \) -print0)

codesign --force --options runtime --timestamp --sign "$identity" \
  --entitlements "$entitlements" "$app"
codesign --verify --deep --strict "$app"

# Stapling adds Contents/CodeResources. Sparkle hashes that file too, so it
# must already exist in the application installed by dragging from the DMG.
if [[ "$notarize" == true ]]; then
  ditto -c -k --sequesterRsrc --keepParent "$app" "$work/submission.zip"
  notarize_and_staple "$work/submission.zip" "$app"
fi

ln -s /Applications "$stage/Applications"
hdiutil create -volname 'DontsApp' -srcfolder "$stage" -format UDZO "$output_dmg"
codesign --force --timestamp --sign "$identity" "$output_dmg"
codesign --verify --strict "$output_dmg"
if [[ "$notarize" == true ]]; then
  notarize_and_staple "$output_dmg" "$output_dmg"
fi
hdiutil verify "$output_dmg"
