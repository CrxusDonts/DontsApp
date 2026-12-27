#!/bin/bash
# Fetch an immutable pair of release assets before signing. No signing keys here.
set -euo pipefail

repo="${GITHUB_REPOSITORY:?Missing GitHub repository}"
snapshot="${RUNNER_TEMP:?Missing runner temp}/flutter-macos-source"
current="$(gh api "repos/$repo/releases/latest" --jq 'select(.draft == false and .prerelease == false) | [.id, .tag_name] | @tsv')"
IFS=$'\t' read -r release_id tag <<< "$current"
[[ "$release_id" =~ ^[1-9][0-9]*$ && "$tag" =~ ^flutter-macos-v([0-9]+\.[0-9]+\.[0-9]+)$ ]] || {
  echo 'GitHub Latest is not a stable macOS release.' >&2
  exit 1
}
archive="DontsApp-${BASH_REMATCH[1]}-macos.zip"
directory="$snapshot/$tag"

case "${1:-}" in
  fetch)
    mkdir "$snapshot" "$directory"
    printf '%s\n' "$current" > "$snapshot/release"
    gh release download "$tag" --repo "$repo" --pattern appcast.xml --dir "$directory"
    if [[ "${FULL_ONLY:-false}" != true && "$tag" != "${GITHUB_REF_NAME:?Missing target tag}" ]]; then
      # A partial network download must never be offered to the diff generator.
      if gh release download "$tag" --repo "$repo" --pattern "$archive" --output "$snapshot/archive.partial"; then
        mv "$snapshot/archive.partial" "$directory/$archive"
      else
        echo '::warning::Could not download the previous ZIP. This build will use a full update.'
      fi
    fi
    printf 'previous=%s\n' "$directory" >> "${GITHUB_OUTPUT:?Missing step output}"
    ;;
  check)
    # The pinned XML was verified by sign_update before generating the new feed.
    if [[ "$tag" == "${GITHUB_REF_NAME:?Missing target tag}" || "$(cat "$snapshot/release")" != "$current" ]] ||
       ! gh release download "$tag" --repo "$repo" --pattern appcast.xml --output - | cmp -s - "$directory/appcast.xml"; then
      echo 'The current release changed during packaging. Rebuild against the latest signed appcast.' >&2
      exit 1
    fi
    ;;
  *)
    echo 'Usage: macos_update_source.sh fetch|check' >&2
    exit 2
    ;;
esac
