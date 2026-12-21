#!/bin/sh
# Keep the Raspberry Pi image (about 600 MB) only on the newest KEEP releases (default 3): older
# releases lose harmony-ng-linux-pi-*.img.xz and its rpi-imager.json, and keep their packages and
# get.sh. Imager's Content Repository URL (releases/latest/download/rpi-imager.json) always names the
# newest release, which keeps its image. Run after a release is published (ci.yml's release job).
#
#   tools/prune-images.sh [KEEP] [--dry-run]
set -eu
KEEP=${1:-3}
DRY=0
[ "${2:-}" = --dry-run ] && DRY=1
REPO=${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}
gh release list -R "$REPO" --exclude-drafts --limit 200 --json tagName,publishedAt \
  -q 'sort_by(.publishedAt) | reverse | .[].tagName' | tail -n +"$((KEEP + 1))" |
  while read -r tag; do
    gh release view "$tag" -R "$REPO" --json assets \
      -q '.assets[].name | select(test("^harmony-ng-linux-pi-.*\\.img\\.xz$") or . == "rpi-imager.json")' |
      while read -r asset; do
        echo "[-] $tag: removing $asset"
        [ "$DRY" = 1 ] || gh release delete-asset "$tag" "$asset" -R "$REPO" -y
      done
  done
echo "[+] Pi images kept on the newest $KEEP releases"
