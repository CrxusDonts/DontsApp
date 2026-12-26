#!/bin/bash
# Build a standalone helper from the same Maven reactor as the cloud service.
set -euo pipefail

cd "$(dirname "$0")/.."
export JAVA_HOME="${GRAALVM_HOME:-${JAVA_HOME:-}}"
if [[ -z "$JAVA_HOME" || ! -x "$JAVA_HOME/bin/native-image" ]] ||
   ! grep -q '^JAVA_VERSION="25[."]' "$JAVA_HOME/release"; then
  echo 'Set GRAALVM_HOME to a GraalVM JDK 25 installation with native-image.' >&2
  exit 2
fi

export PATH="$JAVA_HOME/bin:$PATH"
linker=()
if [[ "$(uname -s)" == Darwin ]]; then
  # Match the deployment target of the macOS Runner, including on newer builders.
  # App Sandbox denies CSunMiscSignal.open. The parent already owns EOF and cancellation.
  linker=(-R:-EnableSignalHandling -H:+UnlockExperimentalVMOptions -H:NativeLinkerOption=-mmacosx-version-min=14.4 -H:-UnlockExperimentalVMOptions)
fi

./mvnw -B -q -pl agent-desktop -am package -DskipTests
target="$PWD/agent-desktop/target"
stage="$(mktemp -d "$target/native.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
native-image "${linker[@]}" --no-fallback -Ob -march=compatibility --enable-native-access=ALL-UNNAMED \
  --parallelism="${NATIVE_IMAGE_THREADS:-6}" -J-Xmx"${NATIVE_IMAGE_HEAP:-7g}" \
  -cp "$target/classes:$(cat "$target/runtime-classpath")" \
  -o "$stage/donts-agent" com.donts.backend.desktop.DesktopMain

# Flutter ships only this executable. Probe it without any sibling libraries
# left by native-image before replacing the last working build.
mkdir "$stage/standalone"
mv "$stage/donts-agent" "$stage/standalone/donts-agent"
printf '%s\n' '{"id":"smoke","method":"hello","params":{}}' \
  | "$stage/standalone/donts-agent" --data-dir "$stage/profile" \
  | grep -F '"version":1' >/dev/null
mv "$stage/standalone/donts-agent" "$target/donts-agent"
echo "Built $target/donts-agent"
