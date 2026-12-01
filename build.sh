#!/usr/bin/env bash
# Builds the pacman repository: one solidping-bin package per architecture,
# each in <out>/<arch>/ with its signed solidping.db.
#
#   ./build.sh [out]        (out defaults to public)
#
# Runs as root in a throwaway archlinux:base-devel container (it adds a user
# and imports the key), as CI does. Locally:
#   docker run --rm --platform linux/amd64 -e GPG_PRIVATE_KEY -v "$PWD:/src" -w /src archlinux:base-devel ./build.sh
#
# GPG_PRIVATE_KEY is the armored signing key (gopass solidping/arch/gpg-private-key).
# Without it the packages and databases are not signed: fine for a test build,
# refused by pacman's default SigLevel.
set -euo pipefail

cd "$(dirname "$0")"
out="$(realpath -m "${1:-public}")"
arches=(x86_64 aarch64 riscv64)
# Release asset of each architecture, as fclairamb/solidping publishes them.
declare -A asset=(
  [x86_64]=solidping-linux-amd64.gz
  [aarch64]=solidping-linux-arm64.gz
  [riscv64]=solidping-linux-riscv64.gz
)

version="$(sed -n 's/^pkgver=//p' solidping-bin/PKGBUILD)"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "build.sh: pkgver must be X.Y.Z (got '$version')" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -R solidping-bin "$work/pkg"

# Fill the checksums: the binaries' from the release, the local files' here.
curl -fsSL -o "$work/checksums.txt" \
  "https://github.com/fclairamb/solidping/releases/download/v${version}/solidping-checksums.txt"
for arch in "${arches[@]}"; do
  sum="$(awk -v f="${asset[$arch]}" '$2 == f || $2 == "*" f { print $1 }' "$work/checksums.txt")"
  if ! [[ "$sum" =~ ^[0-9a-f]{64}$ ]]; then
    echo "build.sh: no sha256 for ${asset[$arch]} in v$version's solidping-checksums.txt" >&2
    exit 1
  fi
  sed -i "s/@SHA256_${arch^^}@/$sum/" "$work/pkg/PKGBUILD"
done
sed -i "s/@SHA256_SERVICE@/$(sha256sum solidping-bin/solidping.service | cut -d' ' -f1)/" "$work/pkg/PKGBUILD"
sed -i "s/@SHA256_SYSUSERS@/$(sha256sum solidping-bin/solidping.sysusers | cut -d' ' -f1)/" "$work/pkg/PKGBUILD"
if grep -n '^[^#]*@SHA256_' "$work/pkg/PKGBUILD"; then
  echo "build.sh: unfilled checksum placeholder in PKGBUILD" >&2
  exit 1
fi

key=
if [[ -n "${GPG_PRIVATE_KEY:-}" ]]; then
  gpg --batch --quiet --import <<<"$GPG_PRIVATE_KEY"
  key="$(gpg --list-secret-keys --with-colons | awk -F: '$1 == "fpr" { print $10; exit }')"
else
  echo "build.sh: GPG_PRIVATE_KEY is not set, building an unsigned repository" >&2
fi

# makepkg refuses to run as root.
id builder >/dev/null 2>&1 || useradd -m builder
mkdir -p "$work/dist"
chown -R builder: "$work"

rm -rf "$out"
for arch in "${arches[@]}"; do
  # The package only installs a prebuilt binary: building it for another
  # architecture is a matter of telling makepkg which one (CARCH).
  sed -e "s/^CARCH=.*/CARCH=\"$arch\"/" -e "s/^CHOST=.*/CHOST=\"$arch-pc-linux-gnu\"/" \
    /etc/makepkg.conf >"$work/makepkg-$arch.conf"
  su builder -c "cd '$work/pkg' && PKGDEST='$work/dist' makepkg --config '$work/makepkg-$arch.conf' --cleanbuild --noconfirm"

  pkgfile="$work/dist/solidping-bin-$version-$(sed -n 's/^pkgrel=//p' solidping-bin/PKGBUILD)-$arch.pkg.tar.zst"
  mkdir -p "$out/$arch"
  cp "$pkgfile" "$out/$arch/"
  if [[ -n "$key" ]]; then
    gpg --batch --yes --detach-sign --no-armor -u "$key" "$out/$arch/$(basename "$pkgfile")"
    repo-add --sign --key "$key" "$out/$arch/solidping.db.tar.gz" "$out/$arch/$(basename "$pkgfile")"
  else
    repo-add "$out/$arch/solidping.db.tar.gz" "$out/$arch/$(basename "$pkgfile")"
  fi
done

# repo-add makes solidping.db (and .files, .sig) symlinks: GitHub Pages
# serves files, so replace each with what it points to.
find "$out" -type l | while read -r link; do
  cp --remove-destination "$(readlink -f "$link")" "$link"
done
cp solidping.gpg index.html "$out/"

echo "build.sh: solidping-bin $version in $out (${arches[*]}), signed: ${key:-no}"
