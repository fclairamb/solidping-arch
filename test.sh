#!/usr/bin/env bash
# Installs solidping-bin from a repository built by build.sh, the way a user
# does: the signing key trusted with pacman-key, the repository in
# pacman.conf, pacman -S. Checks the signatures, the binary and the unit.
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
pacman --disable-sandbox -Sy --noconfirm solidping-bin

solidping --version
getent passwd solidping
test -f /usr/lib/systemd/system/solidping.service
pacman -Qi solidping-bin | grep -E '^(Version|Architecture)'
echo "test.sh: solidping-bin installs from the $arch repository"
