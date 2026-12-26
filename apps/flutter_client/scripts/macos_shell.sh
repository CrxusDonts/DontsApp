#!/bin/bash
# The nested client inherits App Sandbox. Only its private XPC service starts Seatbelt jobs.
set -euo pipefail
if [[ $# -lt 2 || ! -d "$2/Contents/Helpers" ]]; then
  echo 'Usage: macos_shell.sh embed|sign|verify <app> [identity]' >&2
  exit 2
fi
scripts="$(cd "$(dirname "$0")" && pwd)"
source_dir="$scripts/../../../backend/agent-desktop/src/main/macos"
entitlements="$scripts/../macos/Runner/AgentHelper.entitlements"
client="$2/Contents/Helpers/DontsShell.app"
worker_rel=Contents/XPCServices/DontsShellWorker.xpc
client_bin=Contents/MacOS/DontsShell
worker_bin=Contents/MacOS/DontsShellWorker
timestamp=--timestamp=none

case "$1" in
  embed)
    stage="$(mktemp -d "${TMPDIR:-/tmp}/donts-shell.XXXXXXXX")"
    trap 'rm -rf "$stage"' EXIT
    build="$stage/DontsShell.app"
    worker="$build/$worker_rel"
    mkdir -p "$build/Contents/MacOS" "$worker/Contents/MacOS"
    /usr/bin/python3 -B "$source_dir/resources.py" "$build" "$worker" >"$stage/Policy.h"
    compile=(xcrun --sdk macosx clang -arch arm64 -mmacosx-version-min=14.4 -O2 -fobjc-arc
      -fvisibility=hidden -Wall -Wextra -Werror -Wno-unused-parameter -I "$stage" -framework Foundation
      -framework Security "$source_dir/Identity.m")
    "${compile[@]}" "$source_dir/Client.m" -o "$build/$client_bin"
    "${compile[@]}" "$source_dir/Service.m" "$source_dir/Execute.m" "$source_dir/Runtime.m" -o "$worker/$worker_bin"
    mkdir -p "$client"
    ditto "$build" "$client"
    identity="${3:--}"
    ;;
  sign)
    identity="${3:?Developer ID Application identity required}"
    timestamp=--timestamp
    ;;
  verify) ;;
  *) exit 2 ;;
esac
worker="$client/$worker_rel"
for bundle in "$client" "$worker"; do
  [[ -d "$bundle" && ! -L "$bundle" ]] || exit 1
done
for binary in "$client/$client_bin" "$worker/$worker_bin"; do
  [[ -x "$binary" && -f "$binary" && ! -L "$binary" ]] || exit 1
  lipo "$binary" -verify_arch arm64
done
if [[ "$1" != verify ]]; then
  codesign --force --options runtime "$timestamp" --sign "$identity" "$worker"
  codesign --force --options runtime "$timestamp" --sign "$identity" --entitlements "$entitlements" "$client"
fi
codesign --verify --deep --strict "$client"
for bundle in "$client" "$worker"; do
  codesign --display --verbose=2 "$bundle" 2>&1 | grep -E 'CodeDirectory .*flags=.*runtime' >/dev/null
done
# This service has no entitlements. It always starts a separate, restricted Seatbelt job.
worker_entitlements="$(codesign --display --entitlements - --xml "$worker")"
if [[ -n "$worker_entitlements" ]]; then
  echo 'error: Unexpected entitlements on the local command service.' >&2
  exit 1
fi
codesign --display --entitlements - --xml "$client" | plutil -convert xml1 -o - - \
  | diff - <(plutil -convert xml1 -o - "$entitlements")
codesign --verify -R '=identifier "com.ddonts.dontsapp.flutter.shell.worker"' "$worker"
codesign --verify -R '=identifier "com.ddonts.dontsapp.flutter.shell"' "$client"
