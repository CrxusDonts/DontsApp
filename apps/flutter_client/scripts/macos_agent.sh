#!/bin/bash
# Sign from the innermost runtime code out. Only the Agent's launcher needs JIT.
set -euo pipefail
if [[ $# -lt 2 || ! -d "$2/Contents" ]]; then
  echo 'Usage: macos_agent.sh embed|sign|verify <app> [Developer ID Application identity]' >&2
  exit 2
fi
scripts="$(cd "$(dirname "$0")" && pwd)"
helpers="$2/Contents/Helpers"
bundle="$helpers/donts-agent.app"
launcher="$bundle/Contents/MacOS/donts-agent"
runtime="$bundle/Contents/runtime"
sqlite="$bundle/Contents/app/libsqlitejdbc.dylib"
home="$runtime/Contents/Home"
entitlements="$scripts/../macos/Runner/AgentRuntime.entitlements"
identifier=com.ddonts.dontsapp.flutter.agent

case "$1" in
  embed)
    source_app="$scripts/../../../backend/agent-desktop/target/donts-agent.app"
    # Incremental Xcode builds can retain an obsolete standalone helper or old jars.
    mkdir -p "$helpers"
    if [[ -f "$helpers/donts-agent" ]]; then
      codesign --verify -R "=identifier \"$identifier\"" "$helpers/donts-agent"
      unlink "$helpers/donts-agent"
    fi
    if [[ -d "$bundle" && ! -L "$bundle" ]]; then
      [[ "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" == "$identifier" ]]
      rm -rf "$bundle"
    fi
    if [[ ! -d "$source_app" ]]; then
      if [[ -d "$helpers/DontsShell.app" ]]; then
        codesign --verify -R '=identifier "com.ddonts.dontsapp.flutter.shell"' "$helpers/DontsShell.app"
        rm -rf "$helpers/DontsShell.app"
      fi
      echo 'note: Cloud only. Run bash backend/scripts/build-desktop-agent.sh to include the desktop Agent.'
      exit 0
    fi
    [[ ! -L "$bundle" && ! -L "$source_app" ]]
    ditto "$source_app" "$bundle"
    identity="${EXPANDED_CODE_SIGN_IDENTITY:--}"
    timestamp=--timestamp=none
    ;;
  sign)
    identity="${3:?Developer ID Application identity required}"
    timestamp=--timestamp
    ;;
  verify) ;;
  *) exit 2 ;;
esac

[[ -x "$launcher" && ! -L "$launcher" && -f "$bundle/Contents/app/agent.jar" ]]
grep -q '^JAVA_VERSION="25[."]' "$home/release"
minimum_macos() {
  xcrun vtool -arch arm64 -show-build "$1" | awk '$1 == "minos" {print $2}'
}
for file in "$launcher" "$sqlite" "$home/lib/server/libjvm.dylib" "$home/lib/jspawnhelper"; do
  lipo "$file" -verify_arch arm64
  if [[ "$1" != embed ]]; then
    app_min="$(minimum_macos "$2/Contents/MacOS/DontsApp")"
    helper_min="$(minimum_macos "$file")"
    if [[ -z "$app_min" || -z "$helper_min" ]] ||
        ! printf '%s\n' "$helper_min" "$app_min" | sort -V -C; then
      echo "error: Agent component $file requires macOS $helper_min, app targets $app_min." >&2
      exit 1
    fi
  fi
done

if [[ "$1" != verify ]]; then
  sign=(codesign --force --options runtime "$timestamp" --sign "$identity")
  "${sign[@]}" "$sqlite"
  while IFS= read -r -d '' library; do
    "${sign[@]}" "$library"
  done < <(find "$home" -type f -name '*.dylib' -print0)
  "${sign[@]}" --entitlements "$scripts/../macos/Runner/AgentHelper.entitlements" "$home/lib/jspawnhelper"
  "${sign[@]}" "$runtime"
  # Hardened library validation requires an Apple Team ID. An ad hoc build has none.
  if [[ "$identity" == - && "$1" == embed ]]; then
    codesign --force --timestamp=none --sign - --entitlements "$entitlements" "$bundle"
  else
    "${sign[@]}" --entitlements "$entitlements" "$bundle"
  fi
fi
codesign --verify --strict "$sqlite"
codesign --verify --deep --strict "$runtime"
codesign --verify --deep --strict -R "=identifier \"$identifier\"" "$bundle"
codesign --display --entitlements - --xml "$bundle" | plutil -convert xml1 -o - - \
  | diff - <(plutil -convert xml1 -o - "$entitlements")
bash "$scripts/macos_shell.sh" "$1" "$2" "${identity:--}"
