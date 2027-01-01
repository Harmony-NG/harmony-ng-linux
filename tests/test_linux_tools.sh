#!/usr/bin/env bash
# Smoke tests for install/setup_failover.sh and install/flash_rf_dongle.sh (no root, no dongle:
# --help, argument checks and --dry-run only)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FO="$ROOT/install/setup_failover.sh"
FL="$ROOT/install/flash_rf_dongle.sh"
FAIL=0

pass() { echo "  ok  $1"; }
fail() { echo "[-] FAIL: $1"; FAIL=1; }
ok()   { if "$@" >/dev/null 2>&1; then return 0; else return 1; fi; }

# 1. Syntax checks
if bash -n "$FO"; then pass "setup_failover.sh syntax"; else fail "setup_failover.sh syntax"; fi
if bash -n "$FL"; then pass "flash_rf_dongle.sh syntax"; else fail "flash_rf_dongle.sh syntax"; fi

# 2. --help exits 0
if ok "$FO" --help; then pass "setup_failover.sh --help"; else fail "setup_failover.sh --help"; fi
if ok "$FL" --help; then pass "flash_rf_dongle.sh --help"; else fail "flash_rf_dongle.sh --help"; fi

# 3. Missing or unsafe arguments are refused (the settings file is sourced as root)
if ! ok "$FO"; then pass "setup_failover.sh rejects missing args"; else fail "setup_failover.sh rejects missing args"; fi
good=(--eth eth0 --wifi wlan0 --ip 192.0.2.10/24 --gw 192.0.2.1 --dry-run)
for bad in "--eth eth0;id" "--wifi \$(id)" "--ip 192.0.2.10" "--ip 192.0.2.300/24" "--ip 192.0.2.10/33" \
           "--gw 192.0.2.1;id" "--gw example.com" "--wifi eth0" "--dns 1.1.1.1"; do
    read -r opt val <<< "$bad"
    if ! ok "$FO" "${good[@]}" "$opt" "$val"; then pass "setup_failover.sh refuses $bad"; else fail "setup_failover.sh refuses $bad"; fi
done

# 4. --dry-run produces expected output without modifying system
out=$("$FO" "${good[@]}")
if echo "$out" | grep -q "90-harmony-failover" && echo "$out" | grep -q "^IP_CIDR='192.0.2.10/24'$"; then
    pass "setup_failover.sh --dry-run output"
else
    fail "setup_failover.sh --dry-run output"
fi
out=$("$FO" --uninstall --dry-run)
if echo "$out" | grep -q "remove .*90-harmony-failover"; then pass "setup_failover.sh --uninstall --dry-run"; else fail "setup_failover.sh --uninstall --dry-run"; fi

out=$("$FL" --dry-run)
if echo "$out" | grep -q "harmony-ng-rf-dongle" && echo "$out" | grep -q "rf_dongle_version"; then
    pass "flash_rf_dongle.sh --dry-run output"
else
    fail "flash_rf_dongle.sh --dry-run output"
fi
# --port: the mode comes from the port's USB ID (a tty that is no dongle: unknown)
out=$("$FL" --port /dev/null --dry-run)
if echo "$out" | grep -q "mode=unknown port=/dev/null"; then pass "flash_rf_dongle.sh --port looks up the mode"; else fail "flash_rf_dongle.sh --port looks up the mode"; fi
# --record-version with no dongle fails and leaves the file alone
tmp=$(mktemp -d)
echo old > "$tmp/v"
if ! RF_DONGLE_VERSION_FILE="$tmp/v" "$FL" --record-version --port /dev/null >/dev/null 2>&1 && [ "$(cat "$tmp/v")" = old ]; then
    pass "flash_rf_dongle.sh --record-version without an answer keeps the file"
else
    fail "flash_rf_dongle.sh --record-version without an answer keeps the file"
fi
rm -rf "$tmp"

if [[ "$FAIL" -ne 0 ]]; then
    echo "[-] test_linux_tools FAILED"
    exit 1
fi
echo "[+] test_linux_tools passed"
