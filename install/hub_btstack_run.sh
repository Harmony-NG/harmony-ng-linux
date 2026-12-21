#!/bin/sh
# Started by hub_btstack.service, then becomes hub_btstack. It waits first:
# - while Bluetooth is off in the web UI (bt_disabled.conf: hub_daemon then kills hub_btstack and
#   systemd starts this again),
# - while a tool holds /tmp/hub_btstack.lock (at most 120 s, as init.sh on the Hub),
# - for the selected HCI adapter (default hci0, overridable via /data/harmony/bt_hci_dev.conf
#   or BT_HCI_DEV env var), which hciuart or USB brings up late at boot (at most 60 s: then
#   hub_btstack starts anyway and logs that it found no controller).
_raw="${BT_HCI_DEV:-}"
if [ -s /data/harmony/bt_hci_dev.conf ]; then
  _raw=$(tr -d ' \t\r\n' < /data/harmony/bt_hci_dev.conf)
fi
_hci_dev=hci0
if [ -n "$_raw" ]; then
  case "$_raw" in
    hci[0-9]|hci1[0-5]) _hci_dev=$_raw ;;
    [0-9]|1[0-5]) _hci_dev="hci$_raw" ;;
    *) echo "ignoring invalid HCI device '$_raw', using hci0" ;;
  esac
fi
export BT_HCI_DEV="$_hci_dev"
_lock=0
_hci=0
while :; do
  if [ -f /data/harmony/bt_disabled.conf ]; then
    _hci=0
    sleep 5
    continue
  fi
  if [ -f /tmp/hub_btstack.lock ]; then
    _lock=$((_lock + 5))
    if [ "$_lock" -ge 120 ]; then
      echo "/tmp/hub_btstack.lock older than 120 s, removing it"
      rm -f /tmp/hub_btstack.lock
    fi
    sleep 5
    continue
  fi
  [ -e "/sys/class/bluetooth/$_hci_dev" ] && break
  [ "$_hci" -ge 60 ] && { echo "no $_hci_dev after 60 s, starting hub_btstack anyway"; break; }
  sleep 1
  _hci=$((_hci + 1))
done
# Raspberry Pi OS keeps Bluetooth soft-blocked (rfkill) until BlueZ unblocks it; BlueZ is off
# here, so unblock it ourselves or binding the HCI adapter fails with ERFKILL
for _r in /sys/class/rfkill/rfkill*; do
  [ "$(cat "$_r/type" 2>/dev/null)" = bluetooth ] && echo 0 > "$_r/soft" 2>/dev/null
done
# A Raspberry Pi's Broadcom controller starts with a placeholder address that every such Pi
# shares; BlueZ would set the board's own, but hub_btstack takes the controller without it. Write
# the Pi's address once to bt_bd_addr.conf (hub_btstack sets it at power on; edit the file to use
# another one): the firmware's local-bd-address from the device tree, else the one Raspberry Pi
# OS derives from the serial number (b8:27:eb and the serial's last 3 bytes XOR 0xaa).
_conf=/data/harmony/bt_bd_addr.conf
if [ ! -s "$_conf" ] && grep -q "Raspberry Pi" /proc/device-tree/model 2>/dev/null; then
  _addr=
  for _p in $(find /proc/device-tree -name local-bd-address 2>/dev/null); do
    # stored least significant byte first
    _a=$(od -An -tx1 -N6 "$_p" | awk 'NF==6 && $0 ~ /[1-9a-f]/ {print $6":"$5":"$4":"$3":"$2":"$1}')
    [ -n "$_a" ] && { _addr=$_a; break; }
  done
  if [ -z "$_addr" ]; then
    _s=$(tr -d '\0' < /proc/device-tree/serial-number 2>/dev/null | tail -c 6)
    case "$_s" in
      [0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F])
        _addr=$(printf 'b8:27:eb:%02x:%02x:%02x' $((0x$(echo "$_s" | cut -c1-2) ^ 0xaa)) \
          $((0x$(echo "$_s" | cut -c3-4) ^ 0xaa)) $((0x$(echo "$_s" | cut -c5-6) ^ 0xaa))) ;;
    esac
  fi
  if [ -n "$_addr" ]; then
    echo "$_addr" > "$_conf"
    echo "Bluetooth address for this Pi: $_addr (in $_conf)"
  fi
fi
exec /data/harmony/bin/hub_btstack
