#!/bin/bash
set -euo pipefail

if [[ $# -lt 2 || -z "$2" || ! -d "$2/Contents" ]]; then
  echo 'Usage: macos_agent.sh embed|sign|verify <app> [Developer ID Application identity]' >&2
  exit 2
fi

script_dir="$(cd "$(dirname "$0")" && pwd)"
helper="$2/Contents/Helpers/donts-agent"
entitlements="$script_dir/../macos/Runner/AgentHelper.entitlements"

case "$1" in
  embed)
    native="$script_dir/../../../backend/agent-desktop/target/donts-agent"
    # Local Flutter builds can run cloud-only. Never retain a stale helper after a clean.
    if [[ ! -e "$native" ]]; then
      if [[ -e "$helper" || -L "$helper" ]]; then unlink "$helper"; fi
      shell_app="$2/Contents/Helpers/DontsShell.app"
      if [[ -d "$shell_app" ]]; then
        codesign --verify -R '=identifier "com.ddonts.dontsapp.flutter.shell"' "$shell_app"
        rm -rf "$shell_app"
      fi
      echo 'note: Skipping local Agent. Run bash backend/scripts/build-desktop-agent.sh to include it.'
      exit 0
    fi
    mkdir -p "$(dirname "$helper")"
    install -m 755 "$native" "$helper"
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

if [[ ! -f "$helper" || ! -x "$helper" || -L "$helper" ]]; then
  echo 'error: Missing executable Contents/Helpers/donts-agent.' >&2
  exit 1
fi
# GraalVM CE stopped publishing Intel macOS binaries after 25.0.1.
if ! lipo "$helper" -verify_arch arm64; then
  echo 'error: The local Agent must be a native arm64 macOS executable.' >&2
  exit 1
fi

minimum_macos() {
  xcrun vtool -arch arm64 -show-build "$1" | awk '$1 == "minos" {print $2}'
}

if [[ "$1" != embed ]]; then
  app_min="$(minimum_macos "$2/Contents/MacOS/DontsApp")"
  helper_min="$(minimum_macos "$helper")"
  if [[ -z "$app_min" || -z "$helper_min" ]] ||
      ! printf '%s\n' "$helper_min" "$app_min" | sort -V -C; then
    echo "error: Local Agent minimum macOS ($helper_min) must not exceed DontsApp ($app_min)." >&2
    exit 1
  fi
fi

if [[ "$1" != verify ]]; then
  codesign --force --options runtime "$timestamp" --sign "$identity" \
    --identifier com.ddonts.dontsapp.flutter.agent --entitlements "$entitlements" "$helper"
fi
codesign --verify --strict "$helper"
codesign --display --entitlements - --xml "$helper" | plutil -convert xml1 -o - - \
  | diff - <(plutil -convert xml1 -o - "$entitlements")
bash "$script_dir/macos_shell.sh" "$1" "$2" "${identity:--}"
