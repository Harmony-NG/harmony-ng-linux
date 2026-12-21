#!/bin/sh
# Keep core/ on core's newest release (the core-update workflow runs this every 6 hours):
#   - core/ already on it: nothing.
#   - a newer patch or minor release: a PR "core: vX.Y.Z" on branch core/vX.Y.Z, set to squash-merge
#     itself once the required checks pass. Merged, CI on main then releases vX.Y.Z-1
#     (tools/auto-release.sh).
#   - a newer major release: the same PR, labelled needs-review, for a maintainer to merge.
# An open core/* PR for an older release is closed as superseded. Run from a checkout of main, with
# GH_TOKEN allowed to push and open PRs (a token whose PRs start CI: not the workflow's own).
#
#   tools/core-update.sh [--dry-run]    --dry-run: say what it would do, change nothing
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
. "$HERE/tools/release-lib.sh"
DRY=0
[ "${1:-}" = --dry-run ] && DRY=1
run() { if [ "$DRY" = 1 ]; then echo "  (dry run) $*"; else "$@"; fi; }

NEW=$(gh release list -R "$CORE_REPO" --exclude-drafts --exclude-pre-releases --limit 100 \
  --json tagName -q '.[].tagName' | newest_tag)
[ -n "$NEW" ] || { echo "[-] no release tag found in $CORE_REPO" >&2; exit 1; }
CUR=$(core_tag_of "$(core_sha "$HERE")")
MODE=$(decide "$CUR" "$NEW")
echo "[-] core/ is ${CUR:-on no release tag}; $CORE_REPO's newest release is $NEW: $MODE"
[ "$MODE" = none ] && exit 0

BR="core/$NEW"
# older update PRs still open (one held for review, or failing): this one replaces them
gh pr list --state open --json number,headRefName \
  -q ".[] | select(.headRefName | startswith(\"core/\")) | select(.headRefName != \"$BR\") | .number" |
  while read -r n; do
    echo "[-] closing #$n: superseded by $NEW"
    run gh pr close "$n" --delete-branch --comment "Superseded by core $NEW."
  done
if [ -n "$(gh pr list --state open --head "$BR" --json number -q '.[].number')" ]; then
  echo "[-] the PR for $NEW is already open"
  exit 0
fi

cd "$HERE"
# core/ is a submodule: the commit records only which core commit it is on, so the release's commit
# (from ls-remote, the tag's target) is all it needs; core itself is not downloaded
SHA=$(core_sha_of_tag "$NEW")
[ -n "$SHA" ] || { echo "[-] $CORE_REPO has no tag $NEW" >&2; exit 1; }
run git switch -q -c "$BR"
run git update-index --cacheinfo "160000,$SHA,core"
run git commit -q -m "core: $NEW"
run git push -q origin "$BR"

NOTES="https://github.com/$CORE_REPO/releases/tag/$NEW"
DIFF="https://github.com/$CORE_REPO/compare/${CUR:-main}...$NEW"
if [ "$MODE" = auto ]; then
  WHAT="A patch or minor release: this PR squash-merges itself once the required checks pass, and CI on \`main\` then publishes \`$NEW-1\`."
else
  WHAT="**A major release (or core/ was on no release tag): it waits for a maintainer.** Read core's release notes for changes to what a platform must provide (\`platform.h\`, the host build), then merge. CI on \`main\` then publishes \`$NEW-1\`."
fi
BODY="Moves \`core/\` from ${CUR:-an untagged commit} to [$NEW]($NOTES) ([changes]($DIFF)).

$WHAT

Opened by the core-update workflow (tools/core-update.sh)."
run gh pr create --base main --head "$BR" --title "core: $NEW" --body "$BODY"
if [ "$MODE" = auto ]; then
  run gh pr merge "$BR" --auto --squash
else
  run gh label create needs-review --color d93f0b --description "Waits for a maintainer" --force
  run gh pr edit "$BR" --add-label needs-review
fi
echo "[+] PR for core $NEW opened ($MODE)"
