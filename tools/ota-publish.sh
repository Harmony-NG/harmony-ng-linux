#!/bin/sh
# A release's online update folders (install/update.sh), one per update platform, from the release's
# packages (harmony-ng-linux-<arch>.tar.gz) in DIST:
#
#   OUT/linux-<arch>/VERSION               the release (4.0.1-2): update.sh check reads it
#   OUT/linux-<arch>/harmony-ng-linux.tar.gz  the package
#   OUT/linux-<arch>/www.tar.gz            the web UI of the package's core release
#   OUT/linux-<arch>/manifest.json         {"version":"4.0.1","release":"4.0.1-2","platform":...,
#                                          "files":{name:{"sha256":...}}}
#   OUT/linux-<arch>/manifest.json.sig     its Ed25519 signature (core's tools/ota_sign.c)
#
#   tools/ota-publish.sh DIST TAG OUT [WEBUI.tar.gz]
#
# TAG is the release (v4.0.1-2): every package must be that release's (its RELEASE file). The web UI
# is harmony-webui-<core>.tar.gz from the harmony-ng release, checked against its sha256sums.txt,
# unless WEBUI is given. The secret comes from $OTA_SIGNING_KEY, and its public key must be
# src/ota_pubkey.txt's (OTA_PUBKEY: a test's), so a wrong secret publishes nothing. $OTA_SIGN is the
# signing tool, else it is built from core/ with HOSTCC (default cc).
#
# A package built without online updates (no OTA_PLATFORM: core without harmony-ng#960) gets no
# folder. Exits 0 with nothing in OUT when no package has them.
set -eu
DIST=${1:?usage: ota-publish.sh DIST TAG OUT [WEBUI.tar.gz]}
TAG=${2:?usage: ota-publish.sh DIST TAG OUT [WEBUI.tar.gz]}
OUT=${3:?usage: ota-publish.sh DIST TAG OUT [WEBUI.tar.gz]}
WEBUI=${4:-}
HERE=$(cd "$(dirname "$0")/.." && pwd)
RELEASES=${HARMONY_RELEASES:-https://github.com/Harmony-NG/harmony-ng/releases/download}
REL=${TAG#v}
case "$REL" in
  [0-9]*.*-[1-9]*) ;;
  *) echo "[-] $TAG is not a release (v<core>-<number>)" >&2; exit 1 ;;
esac
case "$REL" in *[!0-9.-]*|*-*-*) echo "[-] $TAG is not a release (v<core>-<number>)" >&2; exit 1 ;; esac
CORE=${REL%-*}

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$OUT"

# the packages with online updates
found=""
for p in "$DIST"/harmony-ng-linux-*.tar.gz; do
  [ -f "$p" ] || continue
  case "$p" in *-pi-*) continue ;; esac
  a=$(basename "$p" .tar.gz); a=${a#harmony-ng-linux-}
  mkdir -p "$T/$a"
  tar -xzf "$p" -C "$T/$a"
  d="$T/$a/harmony-ng-linux"
  if [ ! -f "$d/OTA_PLATFORM" ]; then
    echo "[!] $(basename "$p"): built without online updates (core without harmony-ng#960): no update folder"
    continue
  fi
  r=$(tr -d ' \t\r\n' 2>/dev/null < "$d/RELEASE" || true)
  [ "$r" = "$TAG" ] || { echo "[-] $(basename "$p") is release '$r', not $TAG" >&2; exit 1; }
  c=$(tr -d ' \t\r\n' 2>/dev/null < "$d/CORE_VERSION" || true)
  [ "$c" = "v$CORE" ] || { echo "[-] $(basename "$p") is built on core '$c', not v$CORE" >&2; exit 1; }
  found="$found $a"
done
if [ -z "$found" ]; then
  echo "[!] no package with online updates: nothing published"
  exit 0
fi

# the signing tool and the secret, which must be the one of src/ota_pubkey.txt
[ -n "${OTA_SIGNING_KEY:-}" ] || { echo "[-] OTA_SIGNING_KEY is not set: the update folders cannot be signed" >&2; exit 1; }
SIGN=${OTA_SIGN:-}
if [ -z "$SIGN" ]; then
  SIGN="$T/ota_sign"
  ${HOSTCC:-cc} -O2 -I"$HERE/core/payload/source" -o "$SIGN" "$HERE/core/tools/ota_sign.c" "$HERE/core/payload/source/tweetnacl.c"
fi
want=${OTA_PUBKEY:-$(tr -d ' \t\r\n' < "$HERE/src/ota_pubkey.txt")}
have=$("$SIGN" pubkey)
[ "$have" = "$want" ] || { echo "[-] OTA_SIGNING_KEY is not the key of src/ota_pubkey.txt (its public key is $have)" >&2; exit 1; }

# the web UI of the core release
if [ -z "$WEBUI" ]; then
  WEBUI="$T/harmony-webui-v$CORE.tar.gz"
  curl -fsSL -o "$WEBUI" "$RELEASES/v$CORE/harmony-webui-v$CORE.tar.gz"
  curl -fsSL -o "$T/sha256sums.txt" "$RELEASES/v$CORE/sha256sums.txt"
  (cd "$T" && grep " harmony-webui-v$CORE.tar.gz\$" sha256sums.txt | sha256sum -c - >/dev/null) ||
    { echo "[-] harmony-webui-v$CORE.tar.gz does not match the harmony-ng release's sha256sums.txt" >&2; exit 1; }
fi
[ -f "$WEBUI" ] || { echo "[-] no web UI $WEBUI" >&2; exit 1; }

for a in $found; do
  plat=$(tr -d ' \t\r\n' < "$T/$a/harmony-ng-linux/OTA_PLATFORM")
  case "$plat" in linux-*) ;; *) echo "[-] harmony-ng-linux-$a.tar.gz: update platform '$plat'" >&2; exit 1 ;; esac
  f="$OUT/$plat"
  rm -rf "$f" && mkdir -p "$f"
  cp "$DIST/harmony-ng-linux-$a.tar.gz" "$f/harmony-ng-linux.tar.gz"
  cp "$WEBUI" "$f/www.tar.gz"
  echo "$REL" > "$f/VERSION"
  printf '{"version":"%s","release":"%s","platform":"%s","files":{"harmony-ng-linux.tar.gz":{"sha256":"%s"},"www.tar.gz":{"sha256":"%s"}}}\n' \
    "$CORE" "$REL" "$plat" "$(sha256sum "$f/harmony-ng-linux.tar.gz" | cut -d' ' -f1)" "$(sha256sum "$f/www.tar.gz" | cut -d' ' -f1)" \
    > "$f/manifest.json"
  "$SIGN" sign "$f/manifest.json" > "$f/manifest.json.sig"
  echo "[+] $plat: $REL"
done
