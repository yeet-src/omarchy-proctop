#!/bin/sh
# Install a pinned yeet release on Arch, verifying it before anything runs.
#
# Fetches yeet 0.27.0 for this machine's architecture from pkgs.yeet.cx,
# checks the package's sha256 against the values below and its signature
# against the pinned release key, installs it with pacman and starts the
# daemon. Every step must succeed for the next to run. Last, it adds
# yeet's extras with `yeet extra add all`. In this release that is one,
# prompts, which writes a block on using yeet into the instructions of
# each coding agent installed in your home directory (~/.claude/CLAUDE.md
# and the like); `yeet extra remove prompts` takes it back out. Log in
# afterwards with `yeet login`.
#
# Run it from the plugin checkout, which is this repository:
#   sh ~/.config/omarchy/plugins/cx.yeet.proctop/install-yeet.sh

set -eu

version=0.27.0-1
key=F537B2E78670F4F6C75D0E997FE0E3E7218228E6
sha256_x86_64=396711eeff1467b7d5d52078fc2126bad619777ecd509a64e645c5f81faea870
sha256_aarch64=534ad019517564a59a0c910098445f1118b55a8cc8be85887d4992b23490cc7d

# fetch URL FILE MAX_SIZE MAX_SECONDS
#
# Every download is bounded before the checksum ever runs: the server
# has 15s to answer, the whole transfer has MAX_SECONDS, a link that
# drops under 10 KiB/s for 30s counts as stalled, and a response past
# MAX_SIZE is refused (from Content-Length up front, or, with curl 8.4
# or newer, the moment the body crosses it) instead of filling the
# disk. The package is about 63 MiB; the signature and key are bytes.
fetch() {
  curl -fsSL \
    --connect-timeout 15 --max-time "$4" \
    --speed-limit 10240 --speed-time 30 \
    --max-filesize "$3" \
    -o "$2" "$1"
}

main() {
  arch=$(uname -m)
  case $arch in
    x86_64)  sum=$sha256_x86_64 ;;
    aarch64) sum=$sha256_aarch64 ;;
    *) >&2 echo "install-yeet: no yeet package for $arch"; exit 1 ;;
  esac

  pkg="yeet-$version-$arch.pkg.tar.zst"
  base="https://pkgs.yeet.cx/archlinux/os/$arch/stable"

  dir=$(mktemp -d)
  trap 'cd / && rm -rf "$dir"' EXIT
  cd "$dir"

  >&2 echo "Fetching yeet $version for $arch"
  fetch "$base/$pkg" "$pkg" 128M 900
  fetch "$base/$pkg.sig" "$pkg.sig" 16K 60
  fetch https://pkgs.yeet.cx/archlinux/yeet.noarmor.gpg yeet.pub 64K 60

  echo "$sum  $pkg" | sha256sum -c

  sudo pacman-key --add yeet.pub
  sudo pacman-key --lsign-key "$key"
  sudo pacman -U --noconfirm "$pkg"
  # Restart rather than `enable --now`, which leaves a running daemon
  # alone: over an older yeet that would keep the old yeetd serving the
  # new CLI, and it refuses the new CLI's requests. Restart also starts
  # a daemon that is not running, so a first install takes the same path.
  # A restart that fails is left to the wait below, which says where to
  # look.
  sudo systemctl enable yeetd
  sudo systemctl restart yeetd || :

  # systemctl returns once yeetd is forked and its socket appears a moment
  # later. Wait for it, so a yeet login pasted after this script cannot
  # land in that gap and fail with "Daemon Unavailable".
  n=0
  until yeet status >/dev/null 2>&1; do
    n=$((n + 1))
    if [ "$n" -ge 50 ]; then
      >&2 echo "install-yeet: yeetd did not come up; see: journalctl -u yeetd"
      exit 1
    fi
    sleep 0.2
  done

  # Runs as you, not root: the files it edits are under your home. yeet
  # is installed and running by now, so a failure here is reported but
  # does not fail the install.
  yeet extra add all ||
    >&2 echo "install-yeet: could not add yeet's extras; retry with: yeet extra add all"
}

main "$@"
