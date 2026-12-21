#!/bin/sh
# The release's other assets, next to its packages (harmony-ng-linux-<arch>.tar.gz) in DIR:
#   get.sh          install/get.sh, defaulting to REPO (owner/name), the repository it is released
#                   from: the one-line install keeps working wherever the project lives
#   sha256sums.txt  the packages' and get.sh's, which get.sh checks (and the Pi image's, if there)
#
#   tools/release-assets.sh DIR REPO      (the release workflow: REPO=$GITHUB_REPOSITORY)
set -eu
DIR=${1:?usage: release-assets.sh DIR owner/name}
REPO=${2:?usage: release-assets.sh DIR owner/name}
HERE=$(cd "$(dirname "$0")/.." && pwd)
case "$REPO" in
  */*/*|/*|*/|*[!A-Za-z0-9._/-]*) echo "[-] '$REPO' is not owner/name" >&2; exit 1 ;;
  */*) ;;
  *) echo "[-] '$REPO' is not owner/name" >&2; exit 1 ;;
esac
ls "$DIR"/harmony-ng-linux-*.tar.gz >/dev/null 2>&1 || { echo "[-] no harmony-ng-linux-<arch>.tar.gz in $DIR" >&2; exit 1; }

# the default repository, in the REPO line and in the usage line's URL
SRC=$(sed -n 's|^  REPO=\${HARMONY_LINUX_REPO:-\([^}]*\)}$|\1|p' "$HERE/install/get.sh")
[ -n "$SRC" ] || { echo "[-] install/get.sh has no REPO=\${HARMONY_LINUX_REPO:-...} line" >&2; exit 1; }
sed "s|$SRC|$REPO|g" "$HERE/install/get.sh" > "$DIR/get.sh"
grep -q "^  REPO=\${HARMONY_LINUX_REPO:-$REPO}\$" "$DIR/get.sh" || { echo "[-] get.sh: the REPO line was not rewritten" >&2; exit 1; }
chmod 755 "$DIR/get.sh"

# and the Raspberry Pi image and its Imager list, when the release has them
(cd "$DIR" && sha256sum harmony-ng-linux-*.tar.gz get.sh $(ls harmony-ng-linux-pi-*.img.xz rpi-imager.json 2>/dev/null) > sha256sums.txt)
echo "[+] $DIR: get.sh (for $REPO) and sha256sums.txt:"
cat "$DIR/sha256sums.txt"
