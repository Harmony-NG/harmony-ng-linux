#!/bin/sh
# Tag a release, which CI then builds, tests and publishes (the tag push runs ci.yml's release path):
#
#   tools/auto-release.sh new-core   CI on main: when core/ is on a release tag that has no release
#                                    of this project yet (a core update was just merged), tag
#                                    v<core>-1; otherwise nothing
#   tools/auto-release.sh next       the Release workflow's button: the next revision on the current
#                                    core (v4.0.1-2 after v4.0.1-1)
#   ... [--dry-run]
#
# The push needs a token whose pushes start workflows (the release token, MAINTAINING.md), not the workflow's own.
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
. "$HERE/tools/release-lib.sh"
WHAT=${1:?usage: auto-release.sh new-core|next [--dry-run]}
DRY=0
[ "${2:-}" = --dry-run ] && DRY=1

CORE=$(core_tag_of "$(core_sha "$HERE")")
if [ -z "$CORE" ]; then
  [ "$WHAT" = next ] && { echo "[-] core/ is on no core release tag: nothing to release" >&2; exit 1; }
  echo "[-] core/ is on no core release tag: no release"
  exit 0
fi
git -C "$HERE" fetch -q --tags origin
TAGS=$(git -C "$HERE" tag -l "$CORE-*")
case "$WHAT" in
  new-core)
    if [ -n "$(echo "$TAGS" | grep -E "^$(echo "$CORE" | sed 's/\./\\./g')-[1-9][0-9]*\$" || true)" ]; then
      echo "[-] core $CORE already has a release ($(echo "$TAGS" | sort -V | tail -1)): no release"
      exit 0
    fi ;;
  next) ;;
  *) echo "usage: auto-release.sh new-core|next [--dry-run]" >&2; exit 2 ;;
esac
TAG=$(echo "$TAGS" | next_release "$CORE")
echo "[-] releasing $TAG (core $CORE) from $(git -C "$HERE" rev-parse --short HEAD)"
if [ "$DRY" = 1 ]; then
  echo "  (dry run) git tag $TAG && git push origin $TAG"
  exit 0
fi
git -C "$HERE" tag "$TAG"
git -C "$HERE" push -q origin "$TAG"
echo "[+] pushed $TAG: CI builds, tests and publishes it"
