#!/usr/bin/env bash
# Opt-in NetworkManager Ethernet/Wi-Fi failover sharing the same static IPv4 address, as the
# Harmony Hub's network_monitor.sh does:
#   - Ethernet carrier up:   Ethernet holds the address and the default route.
#   - Ethernet carrier down: Wi-Fi takes the same address and the default route.
#
# install.sh installs it as /data/harmony/bin/setup_failover.sh. Usage:
#   sudo /data/harmony/bin/setup_failover.sh --eth eth0 --wifi wlan0 --ip 192.168.1.50/24 --gw 192.168.1.1 [--dry-run]
#   sudo /data/harmony/bin/setup_failover.sh --uninstall
#
# DNS stays with NetworkManager (or /etc/resolv.conf): this script only moves the address and the
# default route.
set -euo pipefail

ETH_IF=""
WIFI_IF=""
IP_CIDR=""
GATEWAY=""
DRY_RUN=0
UNINSTALL=0
DISPATCHER="/etc/NetworkManager/dispatcher.d/90-harmony-failover"
CONF_FILE="/etc/harmony-ng-failover.conf"

usage() {
    cat <<EOF
Usage: $0 --eth <ifname> --wifi <ifname> --ip <a.b.c.d/prefix> --gw <a.b.c.d> [--dry-run]
       $0 --uninstall

Installs a NetworkManager dispatcher script ($DISPATCHER) and its
settings ($CONF_FILE) so Ethernet and Wi-Fi share one static IPv4 address:
  - Ethernet up   -> the address and default route on Ethernet, removed from Wi-Fi
  - Ethernet down -> the address and default route on Wi-Fi (connected as a standby)
Set both NetworkManager connections to add no IPv4 address of their own (see the guide).
--uninstall removes both files.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --eth)       ETH_IF="${2:-}"; shift 2 ;;
        --wifi)      WIFI_IF="${2:-}"; shift 2 ;;
        --ip)        IP_CIDR="${2:-}"; shift 2 ;;
        --gw)        GATEWAY="${2:-}"; shift 2 ;;
        --dry-run)   DRY_RUN=1; shift ;;
        --uninstall) UNINSTALL=1; shift ;;
        -h|--help)   usage; exit 0 ;;
        *)           echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
done

if [[ "$UNINSTALL" -eq 1 ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
        echo "[dry-run] Would remove $DISPATCHER and $CONF_FILE"
        exit 0
    fi
    [[ "$EUID" -eq 0 ]] || { echo "Error: run as root (sudo)." >&2; exit 1; }
    rm -f "$DISPATCHER" "$CONF_FILE"
    echo "[+] Removed $DISPATCHER and $CONF_FILE."
    echo "    The address stays on its interface until the connection is brought up again"
    echo "    (nmcli connection up <name>) or the box restarts."
    exit 0
fi

if [[ -z "$ETH_IF" || -z "$WIFI_IF" || -z "$IP_CIDR" || -z "$GATEWAY" ]]; then
    echo "Error: --eth, --wifi, --ip, and --gw are required." >&2
    usage
    exit 1
fi

# The settings file is sourced as root by the dispatcher: only accept plain names and addresses.
valid_ifname() { [[ "$1" =~ ^[A-Za-z0-9_.-]{1,15}$ ]]; }
valid_ipv4() {
    local o
    [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
    for o in "${BASH_REMATCH[@]:1}"; do (( 10#$o <= 255 )) || return 1; done
}
valid_cidr() {
    [[ "$1" == */* ]] || return 1
    local prefix=${1#*/}
    valid_ipv4 "${1%/*}" && [[ "$prefix" =~ ^[0-9]{1,2}$ ]] && (( 10#$prefix >= 1 && 10#$prefix <= 32 ))
}
valid_ifname "$ETH_IF"  || { echo "Error: --eth '$ETH_IF' is not an interface name." >&2; exit 1; }
valid_ifname "$WIFI_IF" || { echo "Error: --wifi '$WIFI_IF' is not an interface name." >&2; exit 1; }
[[ "$ETH_IF" != "$WIFI_IF" ]] || { echo "Error: --eth and --wifi are the same interface." >&2; exit 1; }
valid_cidr "$IP_CIDR"   || { echo "Error: --ip '$IP_CIDR' is not an IPv4 address/prefix (192.168.1.50/24)." >&2; exit 1; }
valid_ipv4 "$GATEWAY"   || { echo "Error: --gw '$GATEWAY' is not an IPv4 address." >&2; exit 1; }

conf_text() {
    cat <<EOF
ETH_IF='$ETH_IF'
WIFI_IF='$WIFI_IF'
IP_CIDR='$IP_CIDR'
GATEWAY='$GATEWAY'
EOF
}

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] Would write $CONF_FILE:"
    conf_text
    echo "[dry-run] Would install $DISPATCHER (mode 0755)"
    echo "[dry-run] Would verify nmcli is available and trigger initial sync."
    exit 0
fi

if [[ "$EUID" -ne 0 ]]; then
    echo "Error: run as root (sudo)." >&2
    exit 1
fi

if ! command -v nmcli >/dev/null 2>&1; then
    echo "Error: NetworkManager (nmcli) is required." >&2
    exit 1
fi

conf_text > "$CONF_FILE"
chmod 0644 "$CONF_FILE"

cat > "$DISPATCHER" <<'SCRIPT'
#!/usr/bin/env bash
# Managed by harmony-ng-linux setup_failover.sh (setup_failover.sh --uninstall removes it)
IFACE="${1:-}"
CONF="/etc/harmony-ng-failover.conf"
[[ -f "$CONF" ]] || exit 0
# shellcheck source=/dev/null
source "$CONF"

[[ "$IFACE" == "$ETH_IF" || "$IFACE" == "$WIFI_IF" ]] || exit 0

carrier_up() {
    local c="/sys/class/net/$ETH_IF/carrier"
    [[ -f "$c" && "$(cat "$c" 2>/dev/null || echo 0)" == "1" ]]
}

if carrier_up; then
    ip addr del "$IP_CIDR" dev "$WIFI_IF" 2>/dev/null || true
    ip route del default dev "$WIFI_IF" 2>/dev/null || true
    ip addr replace "$IP_CIDR" dev "$ETH_IF"
    ip route replace default via "$GATEWAY" dev "$ETH_IF" metric 100
else
    ip addr del "$IP_CIDR" dev "$ETH_IF" 2>/dev/null || true
    ip route del default dev "$ETH_IF" 2>/dev/null || true
    ip addr replace "$IP_CIDR" dev "$WIFI_IF"
    ip route replace default via "$GATEWAY" dev "$WIFI_IF" metric 200
fi
SCRIPT
chmod 0755 "$DISPATCHER"

echo "[+] Installed $CONF_FILE and $DISPATCHER"
echo "[+] Applying current link state..."
"$DISPATCHER" "$ETH_IF" "up"
echo "[+] Done. Verify with: ip addr show $ETH_IF; ip addr show $WIFI_IF; ip route"
