#!/usr/bin/env bash
# Opt-in NetworkManager Ethernet/Wi-Fi failover sharing the same static IP.
# Mirrors Harmony Hub network_monitor.sh behavior:
#   - When Ethernet carrier is up: Ethernet owns the static IP & default route.
#   - When Ethernet carrier drops: Wi-Fi takes over the same static IP & default route.
#
# Usage:
#   sudo ./tools/setup_failover.sh --eth eth0 --wifi wlan0 --ip 192.168.1.50/24 --gw 192.168.1.1 [--dns 1.1.1.1] [--dry-run]
set -euo pipefail

ETH_IF=""
WIFI_IF=""
IP_CIDR=""
GATEWAY=""
DNS="1.1.1.1 8.8.8.8"
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $0 --eth <ifname> --wifi <ifname> --ip <addr/prefix> --gw <gateway> [--dns "1.1.1.1 8.8.8.8"] [--dry-run]

Configures a NetworkManager dispatcher script (/etc/NetworkManager/dispatcher.d/90-harmony-failover)
so Ethernet and Wi-Fi share the same static IP without conflicts:
  - Ethernet up   -> assigns IP to Ethernet, removes it from Wi-Fi
  - Ethernet down -> assigns IP to Wi-Fi (stays connected as standby)
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --eth)     ETH_IF="${2:-}"; shift 2 ;;
        --wifi)    WIFI_IF="${2:-}"; shift 2 ;;
        --ip)      IP_CIDR="${2:-}"; shift 2 ;;
        --gw)      GATEWAY="${2:-}"; shift 2 ;;
        --dns)     DNS="${2:-}"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *)         echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
done

if [[ -z "$ETH_IF" || -z "$WIFI_IF" || -z "$IP_CIDR" || -z "$GATEWAY" ]]; then
    echo "Error: --eth, --wifi, --ip, and --gw are required." >&2
    usage
    exit 1
fi

DISPATCHER="/etc/NetworkManager/dispatcher.d/90-harmony-failover"
CONF_FILE="/etc/harmony-ng-failover.conf"

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] Would write $CONF_FILE:"
    cat <<EOF
ETH_IF=$ETH_IF
WIFI_IF=$WIFI_IF
IP_CIDR=$IP_CIDR
GATEWAY=$GATEWAY
DNS="$DNS"
EOF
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

cat > "$CONF_FILE" <<EOF
ETH_IF=$ETH_IF
WIFI_IF=$WIFI_IF
IP_CIDR=$IP_CIDR
GATEWAY=$GATEWAY
DNS="$DNS"
EOF

cat > "$DISPATCHER" <<'SCRIPT'
#!/usr/bin/env bash
# Managed by harmony-ng-linux tools/setup_failover.sh
IFACE="${1:-}"
ACTION="${2:-}"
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
