#!/usr/bin/env bash
# Installs the packages of a repository built by build.sh, the way a user
# does: the signing key trusted with pacman-key, the repository in
# pacman.conf, pacman -S. Checks the signatures; solidping-client-bin alone
# (sp runs, nothing of the server comes with it, it removes cleanly), then
# solidping-bin (the binary, the account, the unit, and no sp).
#
#   ./test.sh [out]         (out defaults to public)
#
# Runs as root in a throwaway Arch container, after build.sh with a key.
set -euo pipefail

cd "$(dirname "$0")"
out="$(realpath "${1:-public}")"
arch="$(uname -m)"

pacman-key --init >/dev/null 2>&1
pacman-key --add solidping.gpg
pacman-key --lsign-key "$(gpg --with-colons --show-keys solidping.gpg | awk -F: '$1 == "fpr" { print $10; exit }')"

# shellcheck disable=SC2016 # $arch is for pacman to expand
printf '\n[solidping]\nServer = file://%s/$arch\n' "$out" >>/etc/pacman.conf
pacman --disable-sandbox -Sy

pacman --disable-sandbox -S --noconfirm solidping-client-bin
# Captured rather than piped into grep -q, which can kill sp with SIGPIPE.
version="$(sp --version)"
echo "$version"
help="$(sp --help)"
case "$version" in
  "sp version "[0-9]*) ;;
  *) echo "test.sh: unexpected sp --version: $version" >&2; exit 1 ;;
esac
case "$help" in
  *"sp - solidping CLI"*) ;;
  *) echo "test.sh: sp --help does not describe the solidping CLI" >&2; exit 1 ;;
esac
pacman -Qi solidping-client-bin | grep -E '^(Version|Architecture)'
if [[ -e /usr/bin/solidping ]] || getent passwd solidping >/dev/null; then
  echo "test.sh: solidping-client-bin brought the server along" >&2
  exit 1
fi
pacman --disable-sandbox -R --noconfirm solidping-client-bin >/dev/null
if [[ -e /usr/bin/sp ]]; then
  echo "test.sh: sp is still installed after removal" >&2
  exit 1
fi

pacman --disable-sandbox -S --noconfirm solidping-bin
solidping --version
getent passwd solidping
test -f /usr/lib/systemd/system/solidping.service
pacman -Qi solidping-bin | grep -E '^(Version|Architecture)'
if [[ -e /usr/bin/sp ]]; then
  echo "test.sh: solidping-bin brought sp along" >&2
  exit 1
fi
echo "test.sh: solidping-client-bin and solidping-bin install from the $arch repository, apart"
