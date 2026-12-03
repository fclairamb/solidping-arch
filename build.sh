#!/usr/bin/env bash
# Builds the pacman repository: the solidping-bin (server) and
# solidping-client-bin (the CLI, sp) packages for each architecture, each in
# <out>/<arch>/ with its signed solidping.db. Both take the version of
# solidping-bin/PKGBUILD (pkgver, bumped by Renovate, and pkgrel).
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
# Release asset of each architecture, as fclairamb/solidping publishes them:
# <binary>-linux-<asset_arch>.gz, listed in <binary>-checksums.txt.
declare -A asset_arch=([x86_64]=amd64 [aarch64]=arm64 [riscv64]=riscv64)
# Each package (a directory here) and the release binary it ships.
packages=(solidping-bin solidping-client-bin)
declare -A binary=([solidping-bin]=solidping [solidping-client-bin]=sp)

version="$(sed -n 's/^pkgver=//p' solidping-bin/PKGBUILD)"
release="$(sed -n 's/^pkgrel=//p' solidping-bin/PKGBUILD)"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "build.sh: pkgver must be X.Y.Z (got '$version')" >&2
  exit 1
fi
if ! [[ "$release" =~ ^[0-9]+$ ]]; then
  echo "build.sh: pkgrel must be a number (got '$release')" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Each package's build folder: its PKGBUILD with the version and the
# checksums filled (the binaries' from the release, the local files' here).
rel_url="https://github.com/fclairamb/solidping/releases/download/v${version}"
for pkg in "${packages[@]}"; do
  bin="${binary[$pkg]}"
  dir="$work/pkg/$pkg"
  mkdir -p "$work/pkg"
  cp -R "$pkg" "$dir"
  sed -i -e "s/@PKGVER@/$version/" -e "s/@PKGREL@/$release/" "$dir/PKGBUILD"

  curl -fsSL -o "$work/$bin-checksums.txt" "$rel_url/$bin-checksums.txt"
  for arch in "${arches[@]}"; do
    asset="$bin-linux-${asset_arch[$arch]}.gz"
    sum="$(awk -v f="$asset" '$2 == f || $2 == "*" f { print $1 }' "$work/$bin-checksums.txt")"
    if ! [[ "$sum" =~ ^[0-9a-f]{64}$ ]]; then
      echo "build.sh: no sha256 for $asset in v$version's $bin-checksums.txt" >&2
      exit 1
    fi
    sed -i "s/@SHA256_${arch^^}@/$sum/" "$dir/PKGBUILD"
  done
  if [[ $pkg == solidping-bin ]]; then
    sed -i "s/@SHA256_SERVICE@/$(sha256sum solidping-bin/solidping.service | cut -d' ' -f1)/" "$dir/PKGBUILD"
    sed -i "s/@SHA256_SYSUSERS@/$(sha256sum solidping-bin/solidping.sysusers | cut -d' ' -f1)/" "$dir/PKGBUILD"
  fi
  if grep -n '^[^#]*@[A-Z0-9_]*@' "$dir/PKGBUILD"; then
    echo "build.sh: unfilled placeholder in $pkg/PKGBUILD" >&2
    exit 1
  fi
done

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
  # The packages only install a prebuilt binary: building them for another
  # architecture is a matter of telling makepkg which one (CARCH).
  sed -e "s/^CARCH=.*/CARCH=\"$arch\"/" -e "s/^CHOST=.*/CHOST=\"$arch-pc-linux-gnu\"/" \
    /etc/makepkg.conf >"$work/makepkg-$arch.conf"
  mkdir -p "$out/$arch"
  for pkg in "${packages[@]}"; do
    su builder -c "cd '$work/pkg/$pkg' && PKGDEST='$work/dist' makepkg --config '$work/makepkg-$arch.conf' --cleanbuild --noconfirm"

    name="$pkg-$version-$release-$arch.pkg.tar.zst"
    cp "$work/dist/$name" "$out/$arch/"
    if [[ -n "$key" ]]; then
      gpg --batch --yes --detach-sign --no-armor -u "$key" "$out/$arch/$name"
      repo-add --sign --key "$key" "$out/$arch/solidping.db.tar.gz" "$out/$arch/$name"
    else
      repo-add "$out/$arch/solidping.db.tar.gz" "$out/$arch/$name"
    fi
  done
done

# repo-add makes solidping.db (and .files, .sig) symlinks: GitHub Pages
# serves files, so replace each with what it points to. repo-add also keeps
# the previous database as .old: not published.
find "$out" -type l | while read -r link; do
  cp --remove-destination "$(readlink -f "$link")" "$link"
done
find "$out" -name '*.old*' -delete
cp solidping.gpg index.html "$out/"

echo "build.sh: ${packages[*]} $version-$release in $out (${arches[*]}), signed: ${key:-no}"
