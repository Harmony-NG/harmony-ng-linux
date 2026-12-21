# Shared by tools/core-update.sh, tools/auto-release.sh and tools/prune-images.sh (sourced, POSIX sh).
# The pure functions here have no network access: tests/test_release_tools.sh covers them.

CORE_REPO=${CORE_REPO:-Harmony-NG/harmony-ng}

# a core release tag: v<major>.<minor>.<patch> (core also has tags such as stock-remote)
is_core_tag() {
  echo "$1" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'
}

# newer A B: A is a newer version than B (an empty B is older than anything)
newer() {
  [ -n "$1" ] && [ "$1" != "$2" ] || return 1
  [ -z "$2" ] && return 0
  [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

major() {
  echo "$1" | sed 's/^v//; s/\..*//'
}

# newest_tag: of the core release tags on stdin, the newest (empty when none)
newest_tag() {
  grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1
}

# decide CURRENT NEWEST: what to do about core
#   none    core/ is already on the newest release (or newer)
#   auto    a patch or minor release: the update PR merges itself once CI passes
#   review  a major release, or core/ on no release tag: the PR waits for a maintainer
decide() {
  newer "$2" "$1" || { echo none; return; }
  if [ -z "$1" ] || [ "$(major "$1")" != "$(major "$2")" ]; then echo review; else echo auto; fi
}

# next_release CORE_TAG: the next release of this project on that core, from the tags on stdin
# (v4.0.1-1, v4.0.1-2, ...: one more than the highest revision so far, else 1)
next_release() {
  _n=$(sed -n "s/^$(echo "$1" | sed 's/\./\\./g')-\([1-9][0-9]*\)\$/\1/p" | sort -n | tail -1)
  echo "$1-$(( ${_n:-0} + 1 ))"
}

# core_tag_of SHA: core's release tag on that commit (network: git ls-remote), else empty
core_tag_of() {
  git ls-remote --tags "https://github.com/$CORE_REPO.git" |
    awk -v h="$1" '$1 == h { t = $2; sub("refs/tags/", "", t); sub("\\^\\{\\}$", "", t); print t }' | newest_tag
}

# core_sha_of_tag TAG: the commit core's TAG points to (an annotated tag's target), else empty
core_sha_of_tag() {
  # an annotated tag lists its target as TAG^{}, which sorts after TAG: take that one when there
  git ls-remote --tags "https://github.com/$CORE_REPO.git" "refs/tags/$1" "refs/tags/$1^{}" |
    sort -r -k2 | awk 'NR == 1 { print $1 }'
}

# core_sha [DIR]: the commit core/ is pinned to in the checkout's HEAD
core_sha() {
  git -C "${1:-.}" ls-tree HEAD core | awk '{ print $3 }'
}
