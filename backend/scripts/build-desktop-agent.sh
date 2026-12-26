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
cp "$target/desktop-sqlite/org/sqlite/native/Mac/aarch64/libsqlitejdbc.dylib" "$stage/input/"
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

# Run offline IPC recovery against this exact bundle before replacing the build.
python3 -B scripts/test_desktop_agent.py --verify-bundle "$launcher"
if [[ -e "$target/donts-agent.app" ]]; then
  mv "$target/donts-agent.app" "$stage/previous.app"
fi
mv "$bundle" "$target/donts-agent.app"
echo "Built $target/donts-agent.app"
