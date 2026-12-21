#!/bin/sh
# image/harmony-ng-wifi.py against a stand-in nmcli: what it adds from Imager's network-config.
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
if ! python3 -c 'import yaml' 2>/dev/null; then
  echo "  skip harmony-ng-wifi (needs python3 and PyYAML)"
  exit 0
fi
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok  $1"; }
bad() { echo "[-] FAIL: $1"; fail=1; }

# nmcli: logs each call; "connection show" lists $T/saved (UUID:TYPE:FILENAME) and the SSID of a UUID
cat > "$T/nmcli" <<'EOF'
#!/bin/sh
echo "$*" >> "$NMCLI_LOG"
case "$*" in
  "-t -g UUID,TYPE,FILENAME connection show") cat "$NMCLI_SAVED" 2>/dev/null; exit 0 ;;
  "-g 802-11-wireless.ssid connection show "*) grep "^$5 " "$NMCLI_SSIDS" | cut -d' ' -f2-; exit 0 ;;
  "connection add"*) [ -z "${NMCLI_ADD_FAIL:-}" ] || { echo "Error: boom" >&2; exit 1; }; exit 0 ;;
  "--wait 45 connection up"*) exit 0 ;;
esac
exit 0
EOF
chmod +x "$T/nmcli"

run() { # CASE: runs the script with $T/$CASE.yaml; sets rc
  rm -f "$T/log" "$T/state"
  rc=0
  HARMONY_WIFI_NETWORK_CONFIG="$T/$1.yaml" HARMONY_WIFI_STATE="$T/state" HARMONY_WIFI_NMCLI="$T/nmcli" \
    NMCLI_LOG="$T/log" NMCLI_SAVED="$T/saved" NMCLI_SSIDS="$T/ssids" \
    python3 -I "$HERE/image/harmony-ng-wifi.py" > "$T/out" 2>&1 || rc=$?
}

# what Imager 2.1 writes: an SSID with a space, WPA2
cat > "$T/imager.yaml" <<'EOF'
network:
  version: 2
  ethernets:
    eth0:
      dhcp4: true
      optional: true
  wifis:
    wlan0:
      dhcp4: true
      regulatory-domain: "US"
      access-points:
        "Big Murphy":
          password: "s3cret pass"
      optional: true
EOF
: > "$T/saved"; : > "$T/ssids"
run imager
if [ "$rc" = 0 ] && grep -qx 'connection add type wifi ifname wlan0 con-name Big Murphy ssid Big Murphy connection.autoconnect yes wifi-sec.key-mgmt wpa-psk wifi-sec.psk s3cret pass' "$T/log" \
   && grep -q '^--wait 45 connection up Big Murphy$' "$T/log" && [ -f "$T/state" ]; then
  ok "Imager's WPA2 network is added with key-mgmt wpa-psk, brought up, and marked done"
else bad "Imager's network: rc=$rc"; cat "$T/log" "$T/out"; fi
if grep -q 's3cret' "$T/out"; then bad "the password is printed"; else ok "the password is not printed"; fi

# already saved by NetworkManager: left alone
echo "u-1:802-11-wireless:/etc/NetworkManager/system-connections/Big Murphy.nmconnection" > "$T/saved"
echo "u-1 Big Murphy" > "$T/ssids"
run imager
if [ "$rc" = 0 ] && ! grep -q 'connection add' "$T/log" && [ -f "$T/state" ]; then
  ok "a network with a saved connection is left alone"
else bad "saved network: rc=$rc"; cat "$T/log"; fi

# saved only by netplan (in /run): still added, as that one can vanish
echo "u-2:802-11-wireless:/run/NetworkManager/system-connections/netplan-wlan0-Big Murphy.nmconnection" > "$T/saved"
echo "u-2 Big Murphy" > "$T/ssids"
run imager
if [ "$rc" = 0 ] && grep -q '^connection add' "$T/log"; then
  ok "a network netplan made (not saved by NetworkManager) is added"
else bad "netplan network: rc=$rc"; cat "$T/log"; fi
: > "$T/saved"; : > "$T/ssids"

# open, hidden and WPA3 networks
cat > "$T/kinds.yaml" <<'EOF'
network:
  version: 2
  wifis:
    wlan0:
      access-points:
        "Cafe": {}
        "Hidden":
          hidden: true
          password: "pw12345678"
        "New":
          auth:
            key-management: sae
            password: "pw3"
EOF
run kinds
if [ "$rc" = 0 ] && grep -qx 'connection add type wifi ifname wlan0 con-name Cafe ssid Cafe connection.autoconnect yes' "$T/log" \
   && grep -q 'con-name Hidden .* 802-11-wireless.hidden yes wifi-sec.key-mgmt wpa-psk' "$T/log" \
   && grep -q 'con-name New .* wifi-sec.key-mgmt sae wifi-sec.psk pw3' "$T/log"; then
  ok "open, hidden and WPA3 (sae) networks"
else bad "network kinds: rc=$rc"; cat "$T/log" "$T/out"; fi

# Ethernet only, and no file: done, nothing added
printf 'network:\n  version: 2\n  ethernets:\n    eth0:\n      dhcp4: true\n' > "$T/eth.yaml"
run eth
if [ "$rc" = 0 ] && [ ! -s "$T/log" ] && [ -f "$T/state" ]; then ok "Ethernet only: nothing added"; else bad "eth: rc=$rc"; fi
run missing
if [ "$rc" = 0 ] && [ ! -s "$T/log" ] && [ -f "$T/state" ]; then ok "no network-config: nothing added"; else bad "missing: rc=$rc"; fi

# a failed add: not marked done, so the next boot tries again
NMCLI_ADD_FAIL=1; export NMCLI_ADD_FAIL
run imager
unset NMCLI_ADD_FAIL
if [ "$rc" != 0 ] && [ ! -f "$T/state" ]; then ok "a failed add is retried at the next boot"; else bad "failed add: rc=$rc"; fi

# enterprise (802.1X) is not something Imager writes: reported, not guessed
printf 'network:\n  wifis:\n    wlan0:\n      access-points:\n        "Work":\n          auth:\n            key-management: eap\n' > "$T/eap.yaml"
run eap
if [ "$rc" = 0 ] && ! grep -q 'connection add' "$T/log" 2>/dev/null && grep -q '"Work" skipped: key-management eap' "$T/out"; then
  ok "802.1X is reported and skipped, not retried"
else bad "eap: rc=$rc"; cat "$T/out"; fi

# done once: not run again
touch "$T/state"
rc=0
HARMONY_WIFI_NETWORK_CONFIG="$T/imager.yaml" HARMONY_WIFI_STATE="$T/state" HARMONY_WIFI_NMCLI=/nonexistent \
  python3 -I "$HERE/image/harmony-ng-wifi.py" >/dev/null 2>&1 || rc=$?
if [ "$rc" = 0 ]; then ok "once done, it does nothing"; else bad "done: rc=$rc"; fi

exit "$fail"
