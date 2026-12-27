#!/bin/bash
set -euo pipefail

auth=(--apple-id "${APPLE_ID:?}" --password "${APPLE_PASSWORD:?}" --team-id "${APPLE_TEAM_ID:?}")

notary_result() {
  [[ "$1" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] || exit 2
  # Keep credentials and the ticket payload out of the public workflow logs.
  xcrun notarytool log "$1" "${auth[@]}" | jq -ec '
    select(.archiveFilename | startswith("DontsApp")) |
    {status, statusCode, statusSummary, archiveFilename},
    (.issues[]? | {severity, code, path, architecture, message})'
}

case "${1:-}" in
  log) notary_result "${2:?Missing submission ID}" ;;
  submit)
    upload="${2:?Missing submission path}"
    target="${3:?Missing staple target}"
    result="$(xcrun notarytool submit "$upload" "${auth[@]}" --wait --timeout 30m --output-format json)"
    id="$(jq -er .id <<< "$result")"
    status="$(jq -er .status <<< "$result")"
    echo "Apple submission $id ($status)"
    if [[ "$status" != Accepted ]]; then
      notary_result "$id"
      exit 1
    fi
    xcrun stapler staple "$target"
    xcrun stapler validate "$target"
    ;;
  *) echo 'Expected log <submission-id> or submit <archive> <staple-target>' >&2; exit 2 ;;
esac
