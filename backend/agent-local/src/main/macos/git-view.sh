set -eu
# This fixed setup runs in Seatbelt with read-only project access. Nothing is sourced.
umask 077
[ -x /Library/Developer/CommandLineTools/usr/bin/git ] || exit 70
[ "$PWD" = "$GIT_WORK_TREE" ] || exit 71
[ "$GIT_DIR" = "${TMPDIR%/}/git" ] || exit 72
base="$GIT_WORK_TREE/.git"
[ ! -L "$base" ] && [ -d "$base" ] || exit 73
/bin/mkdir -m 700 "$GIT_DIR" "$GIT_DIR/info" "${TMPDIR%/}/bin"
for name in HEAD index packed-refs refs objects; do
  source="$base/$name"
  [ ! -L "$source" ] || exit 74
  case "$name" in
    HEAD)
      [ -f "$source" ] || exit 75
      /usr/bin/head -c 4097 "$source" > "$GIT_DIR/HEAD"
      size=$(/usr/bin/wc -c < "$GIT_DIR/HEAD")
      [ "$size" -gt 0 ] && [ "$size" -le 4096 ] || exit 76
      continue
      ;;
    refs|objects) [ -d "$source" ] || exit 77 ;;
    *) [ ! -e "$source" ] && continue; [ -f "$source" ] || exit 78 ;;
  esac
  /bin/ln -s "$source" "$GIT_DIR/$name"
done
printf '%s\n' '.*
*.pem
*.key
*.p12
*.pfx
*.pkcs12
*.jks
*.keystore
*.keychain
*.keychain-db
*.env
*.kdbx
id_rsa*
id_dsa*
id_ecdsa*
id_ed25519*
netrc*
credential*
secret*
token*
password*
kubeconfig*
keychain*
service[-_]account*
private[-_]key*
api[-_]key*' > "$GIT_DIR/info/exclude"
printf '%s\n' '#!/bin/sh
set -eu
case "${1-}" in
  status|diff|log) ;;
  *) echo "Read-only Git view supports status, diff and log." >&2; exit 64 ;;
esac
if [ "$PWD" != "$GIT_WORK_TREE" ]; then
  echo "Run Git queries from the selected project root." >&2
  exit 64
fi
export GIT_WORK_TREE=.
exec /Library/Developer/CommandLineTools/usr/bin/git --no-pager -c core.ignoreCase=true -c core.hooksPath=/dev/null -c core.fsmonitor=false "$@"' > "${TMPDIR%/}/bin/git"
/bin/chmod 500 "${TMPDIR%/}/bin/git"
