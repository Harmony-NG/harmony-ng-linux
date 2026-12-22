#!/bin/sh
# Install or update harmony-ng-linux from its latest GitHub release, in one line, on the board:
#
#   curl -fsSL https://github.com/Harmony-NG/harmony-ng-linux/releases/latest/download/get.sh | sudo sh
#
# It picks the package for this CPU (arm64, armhf or x86_64), checks it against the release's
# sha256sums.txt, and runs the package's install/install.sh, which downloads the matching web UI and
# installs and starts the services. Settings in /data/harmony stay. Options after `sh -s --` go to
# install.sh (for example `| sudo sh -s -- --no-start`).
#
#   HARMONY_LINUX_VERSION=v4.0.1-1   that release instead of the latest
#   HARMONY_LINUX_REPO=owner/name    another repository (the release workflow writes its own here)
#
# Needs curl or wget, tar, gzip and sha256sum (all in Debian and Raspberry Pi OS).
set -eu

# all in main, called on the last line: a download cut short runs nothing
main() {
  REPO=${HARMONY_LINUX_REPO:-Harmony-NG/harmony-ng-linux}
  VERSION=${HARMONY_LINUX_VERSION:-latest}
  # test seams: a local release folder and a pretend CPU or user
  BASE=${HARMONY_LINUX_RELEASE_BASE:-}
  MACH=${HARMONY_LINUX_MACHINE:-$(uname -m)}
  UID_NOW=${HARMONY_LINUX_UID:-$(id -u)}

  die() { echo "[-] $*" >&2; exit 1; }

  [ "$UID_NOW" = 0 ] || die "Run as root: curl -fsSL <url> | sudo sh"
  [ "$(uname -s)" = Linux ] || [ -n "$BASE" ] || die "This is for Linux (this is $(uname -s))."

  case "$MACH" in
    aarch64|arm64) ARCH=arm64 ;;
    armv7l|armv8l|armhf) ARCH=armhf ;;
    x86_64|amd64) ARCH=x86_64 ;;
    armv6l|armv5*) die "$MACH is not supported: the armhf build needs an ARMv7 CPU or newer (a Pi 2 or newer; not a Pi Zero, Zero W or Pi 1)." ;;
    *) die "No package for this CPU ($MACH): arm64, armhf (ARMv7+) and x86_64 only. Build it from source instead (docs/building.md)." ;;
  esac

  if [ -z "$BASE" ]; then
    case "$VERSION" in
      latest) BASE="https://github.com/$REPO/releases/latest/download" ;;
      v[0-9]*) BASE="https://github.com/$REPO/releases/download/$VERSION" ;;
      [0-9]*) BASE="https://github.com/$REPO/releases/download/v$VERSION" ;;
      *) die "HARMONY_LINUX_VERSION='$VERSION': a release tag such as v4.0.1-1" ;;
    esac
  fi

  if command -v curl >/dev/null; then
    fetch() { curl -fsSL --retry 2 -o "$2" "$1"; }
  elif command -v wget >/dev/null; then
    fetch() { wget -q -O "$2" "$1"; }
  else
    die "Needs curl or wget: sudo apt install curl"
  fi
  for t in tar gzip sha256sum; do command -v "$t" >/dev/null || die "Needs $t."; done

  TMP=$(mktemp -d)
  trap 'rm -rf "$TMP"' EXIT
  PKG="harmony-ng-linux-$ARCH.tar.gz"

  echo "[-] Downloading $PKG ($VERSION) from $BASE"
  fetch "$BASE/$PKG" "$TMP/$PKG" || die "Could not download $BASE/$PKG"
  fetch "$BASE/sha256sums.txt" "$TMP/sha256sums.txt" || die "Could not download $BASE/sha256sums.txt"
  grep -q " $PKG\$" "$TMP/sha256sums.txt" || die "sha256sums.txt has no line for $PKG"
  (cd "$TMP" && grep " $PKG\$" sha256sums.txt | sha256sum -c - >/dev/null 2>&1) ||
    die "$PKG does not match the release's sha256sums.txt: not installed."

  mkdir "$TMP/pkg"
  tar -xzf "$TMP/$PKG" -C "$TMP/pkg"
  [ -f "$TMP/pkg/harmony-ng-linux/install/install.sh" ] || die "$PKG has no harmony-ng-linux/install/install.sh"
  REL=$(cat "$TMP/pkg/harmony-ng-linux/RELEASE" 2>/dev/null || echo "$VERSION")
  echo "[-] Installing harmony-ng-linux $REL ($ARCH)"
  # stdin is this script when piped: install.sh must not read it
  sh "$TMP/pkg/harmony-ng-linux/install/install.sh" "$@" </dev/null
}

main "$@"
