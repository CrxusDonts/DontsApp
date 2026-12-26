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
# Exercise a restart with a real command receipt and a pending approval. A changed
# Jackson record constructor can compile on the JVM but fail in a native image.
mkdir -m 700 "$stage/profile"
fixture="$stage/profile/49cabdee-1095-4d85-a40c-1c0fd8721f97.json"
cat >"$fixture" <<'EOF'
{
  "version": 1, "id": "49cabdee-1095-4d85-a40c-1c0fd8721f97", "updatedAt": 1,
  "turns": [{
    "input": {
      "operationId": "c696a24e-717f-4295-a879-c2e159144112",
      "text": "Check the change", "provider": "openai", "model": "synthetic",
      "access": "execute", "commandMode": "shell"
    },
    "taskId": "76a6c594-42f7-40bc-89a3-7b81a2a3e484", "status": "awaiting_approval",
    "answer": "", "steps": [], "children": [],
    "effects": [
      {"id":"a","tool":"execute","path":".","digest":"a","state":"resolved",
       "status":"success","gitRead":true,"command":{"exitCode":0}},
      {"id":"b","tool":"execute","path":".","digest":"b","state":"awaiting_approval"}
    ],
    "requests": 0, "usage": {"inputTokens":0,"outputTokens":0,"cachedTokens":0}, "settled": 0
  }]
}
EOF
chmod 600 "$fixture"
if ! "$stage/standalone/donts-agent" --data-dir "$stage/profile" >"$stage/check" <<'EOF'
{"id":"smoke","method":"hello","params":{}}
{"id":"history","method":"get","params":{"conversationId":"49cabdee-1095-4d85-a40c-1c0fd8721f97"}}
{"id":"enable","method":"memory","params":{"action":"settings","revision":1,"enabled":true}}
{"id":"read","method":"memory","params":{"action":"list"}}
EOF
then
  echo 'Native profile startup failed. Check desktop record reachability metadata.' >&2
  exit 1
fi
grep -F '"version":2' "$stage/check" >/dev/null
for expected in '"gitRead":true' '"exitCode":0' '"state":"expired"'; do
  if ! grep -F '"id":"history"' "$stage/check" | grep -F "$expected" >/dev/null; then
    echo 'Native approval recovery failed. Check desktop record reachability metadata.' >&2
    exit 1
  fi
done
grep -F '"id":"read"' "$stage/check" | grep -F '"enabled":true' >/dev/null
mv "$stage/standalone/donts-agent" "$target/donts-agent"
echo "Built $target/donts-agent"
