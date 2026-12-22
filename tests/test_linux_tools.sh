#!/usr/bin/env bash
# Smoke tests for tools/setup_failover.sh and tools/flash_rf_dongle.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0

pass() { echo "  ok  $1"; }
fail() { echo "[-] FAIL: $1"; FAIL=1; }

# 1. Syntax checks
if bash -n "$ROOT/tools/setup_failover.sh"; then pass "setup_failover.sh syntax"; else fail "setup_failover.sh syntax"; fi
if bash -n "$ROOT/tools/flash_rf_dongle.sh"; then pass "flash_rf_dongle.sh syntax"; else fail "flash_rf_dongle.sh syntax"; fi

# 2. --help exits 0
if "$ROOT/tools/setup_failover.sh" --help >/dev/null 2>&1; then pass "setup_failover.sh --help"; else fail "setup_failover.sh --help"; fi
if "$ROOT/tools/flash_rf_dongle.sh" --help >/dev/null 2>&1; then pass "flash_rf_dongle.sh --help"; else fail "flash_rf_dongle.sh --help"; fi

# 3. Missing required arguments fails cleanly
if ! "$ROOT/tools/setup_failover.sh" >/dev/null 2>&1; then pass "setup_failover.sh rejects missing args"; else fail "setup_failover.sh rejects missing args"; fi

# 4. --dry-run produces expected output without modifying system
out=$("$ROOT/tools/setup_failover.sh" --eth eth0 --wifi wlan0 --ip 192.0.2.10/24 --gw 192.0.2.1 --dry-run)
if echo "$out" | grep -q "90-harmony-failover" && echo "$out" | grep -q "192.0.2.10/24"; then
    pass "setup_failover.sh --dry-run output"
else
    fail "setup_failover.sh --dry-run output"
fi

out=$("$ROOT/tools/flash_rf_dongle.sh" --dry-run)
if echo "$out" | grep -q "harmony-ng-rf-dongle" && echo "$out" | grep -q "rf_dongle_version"; then
    pass "flash_rf_dongle.sh --dry-run output"
else
    fail "flash_rf_dongle.sh --dry-run output"
fi

if [[ "$FAIL" -ne 0 ]]; then
    echo "[-] test_linux_tools FAILED"
    exit 1
fi
echo "[+] test_linux_tools passed"
