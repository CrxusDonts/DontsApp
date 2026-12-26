#!/bin/bash
# Ship only the desktop host, its Maven runtime jars and a private Java runtime.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -sm)" != 'Darwin arm64' ]]; then
  echo 'The desktop Agent requires an Apple Silicon macOS builder.' >&2
  exit 2
fi
export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 25)}"
if [[ ! -x "$JAVA_HOME/bin/jpackage" ]] || ! grep -q '^JAVA_VERSION="25[."]' "$JAVA_HOME/release"; then
  echo 'Set JAVA_HOME to a macOS arm64 JDK 25 installation with jpackage and jlink.' >&2
  exit 2
fi

export PATH="$JAVA_HOME/bin:$PATH"
./mvnw -B -q -pl agent-desktop -am package -DskipTests
target="$PWD/agent-desktop/target"
stage="$(mktemp -d "$target/bundle.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/input"
cp "$target"/agent-desktop-*.jar "$stage/input/agent.jar"
# Keep the reactor's classpath order, including when two SDKs ship different OkHttp artifacts.
IFS=':' read -r -a jars <<<"$(cat "$target/runtime-classpath")"
for jar in "${jars[@]}"; do
  [[ -r "$jar" && -f "$jar" ]] || { echo "Missing Maven runtime jar: $jar" >&2; exit 1; }
  if [[ -e "$stage/input/${jar##*/}" ]]; then
    echo "Duplicate desktop dependency: ${jar##*/}" >&2
    exit 1
  fi
  cp "$jar" "$stage/input/"
done

modules="$(python3 -B scripts/desktop_modules.py "$stage/input" "$target/jdeps-missing.txt")"
echo "jlink roots: $modules"
# Load SQLite from the signed bundle. A transient extraction would be unsigned
# and rejected by Hardened Runtime library validation.
unzip -p "$stage/input"/sqlite-jdbc-*.jar org/sqlite/native/Mac/aarch64/libsqlitejdbc.dylib >"$stage/input/libsqlitejdbc.dylib"
lipo "$stage/input/libsqlitejdbc.dylib" -verify_arch arm64
codesign --force --sign - "$stage/input/libsqlitejdbc.dylib"
# jpackage runs jlink, then supplies a launcher with a fixed main class and no system JDK lookup.
jpackage --type app-image --name donts-agent --input "$stage/input" --dest "$stage" \
  --main-jar agent.jar --main-class com.donts.backend.desktop.DesktopMain \
  --mac-package-identifier com.ddonts.dontsapp.flutter.agent \
  --java-options '-Dorg.sqlite.lib.path=$APPDIR' \
  --add-modules "$modules" \
  --jlink-options '--strip-native-commands --no-man-pages --no-header-files --strip-debug --compress zip-6' \
  --java-options '--enable-native-access=ALL-UNNAMED -XX:+DisableAttachMechanism -XX:-UsePerfData -Djava.awt.headless=true -Xmx512m'
bundle="$stage/donts-agent.app"
launcher="$bundle/Contents/MacOS/donts-agent"
lipo "$launcher" -verify_arch arm64
grep '^MODULES=' "$bundle/Contents/runtime/Contents/Home/release"
# This private helper never requests microphone access or opens a Dock window.
plutil -remove NSMicrophoneUsageDescription "$bundle/Contents/Info.plist" 2>/dev/null || true
plutil -insert LSBackgroundOnly -bool true "$bundle/Contents/Info.plist"
codesign --force --sign - "$bundle"

# Verify old and current receipts, expiry and a second cold start before replacing the build.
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
      {"id":"old","tool":"execute","path":".","digest":"old","state":"resolved",
       "status":"failed","command":{"exitCode":7,"code":"command_failed"}},
      {"id":"a","tool":"execute","path":".","digest":"a","state":"resolved",
       "status":"success","gitRead":true,"command":{"exitCode":0}},
      {"id":"b","tool":"execute","path":".","digest":"b","state":"awaiting_approval","runtime":"java"}
    ],
    "deadlineMillis": 1, "toolCount": 0, "requests": 0, "usage": {"inputTokens":0,"outputTokens":0,"cachedTokens":0}, "settled": 0
  }]
}
EOF
chmod 600 "$fixture"
if ! "$launcher" --data-dir "$stage/profile" >"$stage/check" <<'EOF'
{"id":"smoke","method":"hello","params":{}}
{"id":"history","method":"get","params":{"conversationId":"49cabdee-1095-4d85-a40c-1c0fd8721f97"}}
{"id":"enable","method":"memory","params":{"action":"settings","revision":1,"enabled":true}}
{"id":"read","method":"memory","params":{"action":"list"}}
EOF
then
  echo 'Desktop profile startup failed.' >&2
  exit 1
fi
grep -F '"version":2' "$stage/check" >/dev/null
# Read the recovered profile in a second process. A pre-Git receipt has no permission fields.
"$launcher" --data-dir "$stage/profile" >"$stage/reopen" <<'EOF'
{"id":"history","method":"get","params":{"conversationId":"49cabdee-1095-4d85-a40c-1c0fd8721f97"}}
EOF
for expected in '"gitRead":true' '"exitCode":0' '"exitCode":7' '"state":"expired"' '"runtime":"java"'; do
  if ! grep -F '"id":"history"' "$stage/check" | grep -F "$expected" >/dev/null ||
      ! grep -F '"id":"history"' "$stage/reopen" | grep -F "$expected" >/dev/null; then
    echo 'Desktop approval recovery failed.' >&2
    exit 1
  fi
done
grep -F '"id":"read"' "$stage/check" | grep -F '"enabled":true' >/dev/null
if [[ -e "$target/donts-agent.app" ]]; then
  mv "$target/donts-agent.app" "$stage/previous.app"
fi
mv "$bundle" "$target/donts-agent.app"
echo "Built $target/donts-agent.app"
