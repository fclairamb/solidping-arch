# solidping-arch

> **The canonical repository is now `https://pkg.solidping.io/arch/$arch`**, built by [fclairamb/solidping-packages](https://github.com/fclairamb/solidping-packages) with the deb, rpm and apk packages. It ships the same `solidping-bin` and `solidping-client-bin`, signed with the same key, so switching is one line: in `/etc/pacman.conf`, replace `Server = https://arch.solidping.io/$arch` with `Server = https://pkg.solidping.io/arch/$arch`, then run `sudo pacman -Sy`. No new key to trust. `arch.solidping.io` keeps working for existing users.

A pacman repository for [SolidPing](https://github.com/fclairamb/solidping) on Arch Linux and its derivatives (CachyOS, EndeavourOS, Manjaro, Arch Linux ARM). It ships `solidping-bin`: the release binary, a systemd unit and a system user; and `solidping-client-bin` (provides `solidping-client`): the SolidPing CLI, `sp`, alone in `/usr/bin/sp`, to manage and monitor SolidPing instances. Neither depends on the other. Packages and databases are signed. Architectures: `x86_64`, `aarch64`, `riscv64`.

## Install

Trust the signing key (fingerprint `5750 3231 B9BC 8463 C99B  C310 87F4 C87E 4672 3C31`):

```bash
curl -fsSL https://arch.solidping.io/solidping.gpg | sudo pacman-key --add -
sudo pacman-key --lsign-key 57503231B9BC8463C99BC31087F4C87E46723C31
```

Add the repository to `/etc/pacman.conf`:

```ini
[solidping]
Server = https://pkg.solidping.io/arch/$arch
```

Install and start it:

```bash
sudo pacman -Sy solidping-bin
sudo systemctl enable --now solidping
```

The CLI alone: `sudo pacman -Sy solidping-client-bin`.

SolidPing listens on http://localhost:4000. Its data lives in `/var/lib/solidping`, and the first login is printed in `journalctl -u solidping`. `pacman -Syu` upgrades it with the rest of the system.

## How it works

- `solidping-bin/PKGBUILD` is a template: `pkgver` is the packaged SolidPing release, and `build.sh` fills the checksums from that release's `solidping-checksums.txt`.
- `solidping-client-bin/PKGBUILD` is a template too: `build.sh` fills its `pkgver` and `pkgrel` from `solidping-bin/PKGBUILD` (one version for both packages) and its checksums from the release's `sp-checksums.txt`.
- Renovate bumps `pkgver` in `solidping-bin/PKGBUILD` on each SolidPing release (both packages follow) and automerges the PR once its build passes.
- Each push to `main` runs `build.sh` (both packages for each architecture, signed, with `repo-add`), installs the result with pacman (`test.sh`: `solidping-client-bin` alone, then `solidping-bin`), then publishes it to GitHub Pages. Only the current version is kept.
- The site is served at `arch.solidping.io`: a CNAME to `fclairamb.github.io.` in the OVH zone of `solidping.io`, and the custom domain of this repository's Pages. Keep both while the repository is live, and delete the CNAME if Pages is ever turned off: a CNAME to GitHub Pages that no site claims can be taken over.
- To republish the same version with a packaging fix, bump `pkgrel` in `solidping-bin/PKGBUILD` (both packages take it). Reset it to 1 when `pkgver` moves.

Build and test locally (needs Docker):

```bash
export GPG_PRIVATE_KEY="$(gopass show solidping/arch/gpg-private-key)"
docker run --rm --platform linux/amd64 -e GPG_PRIVATE_KEY -v "$PWD:/src" -w /src archlinux:base-devel bash -c './build.sh && ./test.sh'
```

## Secrets

- `GPG_PRIVATE_KEY` (repository secret): the armored signing key, from gopass `solidping/arch/gpg-private-key`. Its public half is `solidping.gpg`, the fingerprint is in gopass `solidping/arch/gpg-fingerprint`.

## The AUR

This repository exists because AUR account registration was closed in late 2026 (fclairamb/solidping#971). The AUR packaging lives in `deploy/aur/` of the main repository and does not depend on this one. Once `solidping-bin` is on the AUR, this repository can be archived. Both packages share the name `solidping-bin`, so users can move from one to the other.
