#!/bin/sh
# tools/release-lib.sh's decisions: which core release is newest, whether an update merges itself or
# waits for a maintainer, and the next release tag. No network.
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
. "$HERE/tools/release-lib.sh"
fail=0
eq() { # WHAT GOT WANT
  if [ "$2" = "$3" ]; then echo "  ok  $1"; else echo "[-] FAIL: $1: got '$2', want '$3'"; fail=1; fi
}

eq "newest core tag (numeric, not text, order; other tags ignored)" \
  "$(printf 'v4.0.1\nstock-remote\nv4.0.10\nv4.0.9\nv3.1.2\nv4.1.0-beta\n' | newest_tag)" v4.0.10
eq "no core tags" "$(printf 'stock-remote\n' | newest_tag)" ""

eq "same release: none" "$(decide v4.0.1 v4.0.1)" none
eq "core/ ahead of the newest release: none" "$(decide v4.0.2 v4.0.1)" none
eq "patch: auto" "$(decide v4.0.1 v4.0.2)" auto
eq "minor: auto" "$(decide v4.0.1 v4.1.0)" auto
eq "minor, two digits: auto" "$(decide v4.9.0 v4.10.0)" auto
eq "major: review" "$(decide v4.0.1 v5.0.0)" review
eq "core/ on no tag: review" "$(decide "" v4.0.2)" review

eq "first release on a core" "$(printf '' | next_release v4.0.2)" v4.0.2-1
eq "next revision" "$(printf 'v4.0.1-1\nv4.0.1-2\n' | next_release v4.0.1)" v4.0.1-3
eq "revisions numeric, not text" "$(printf 'v4.0.1-9\nv4.0.1-10\n' | next_release v4.0.1)" v4.0.1-11
eq "another core's tags ignored" "$(printf 'v4.0.1-5\nv4.0.10-2\n' | next_release v4.0.1)" v4.0.1-6
eq "a dot is not a wildcard" "$(printf 'v4x0x1-7\n' | next_release v4.0.1)" v4.0.1-1

eq "is_core_tag v4.0.1" "$(is_core_tag v4.0.1 && echo y || echo n)" y
eq "is_core_tag stock-remote" "$(is_core_tag stock-remote && echo y || echo n)" n

[ "$fail" = 0 ] && echo "[+] test_release_tools passed" || echo "[-] test_release_tools FAILED"
exit "$fail"
