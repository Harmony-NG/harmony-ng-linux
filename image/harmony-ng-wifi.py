#!/usr/bin/python3
"""The Wi-Fi networks Raspberry Pi Imager wrote to the card, as NetworkManager connections.

Imager puts its Wi-Fi settings in /boot/firmware/network-config (netplan, read by cloud-init). On
this image cloud-init read them but the Wi-Fi connection never reached NetworkManager: the Pi came
up with only an eth0 connection, so a Pi without Ethernet (a 3A+) never joined the network. This
adds each Wi-Fi network in that file as a NetworkManager connection of its own, saved in
/etc/NetworkManager/system-connections, with the security type set (as
`nmcli con add type wifi ... wifi-sec.key-mgmt wpa-psk`, which joins where
`nmcli dev wifi connect` fails with "key-mgmt: property is missing").

A network that already has such a saved connection is left alone. When every network is in place
it writes STATE and harmony-ng-wifi.service does not run again. The password is never printed.

Environment, for the tests: HARMONY_WIFI_NETWORK_CONFIG (/boot/firmware/network-config),
HARMONY_WIFI_STATE (/var/lib/harmony-ng-linux/wifi-from-imager.done), HARMONY_WIFI_NMCLI (nmcli).
"""
import os
import subprocess
import sys

CONFIG = os.environ.get("HARMONY_WIFI_NETWORK_CONFIG", "/boot/firmware/network-config")
STATE = os.environ.get("HARMONY_WIFI_STATE", "/var/lib/harmony-ng-linux/wifi-from-imager.done")
NMCLI = os.environ.get("HARMONY_WIFI_NMCLI", "nmcli")
SAVED = "/etc/NetworkManager/system-connections/"


def log(msg):
    print("harmony-ng-wifi: " + msg, flush=True)


def done(msg):
    log(msg)
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        f.write(msg + "\n")
    return 0


def nmcli(*args, check=True):
    r = subprocess.run([NMCLI, *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if check and r.returncode != 0:
        raise RuntimeError("nmcli %s: %s" % (args[0] if args else "", r.stderr.strip()))
    return r


def networks(cfg):
    """(interface, ssid, settings) for each access point under network.wifis."""
    net = (cfg or {}).get("network", cfg) or {}
    for iface, wifi in ((net.get("wifis") or {}).items()):
        for ssid, ap in ((wifi or {}).get("access-points") or {}).items():
            yield str(iface), str(ssid), ap or {}


def security(ap):
    """nmcli arguments for an access point's security: WPA2 or WPA3 personal, or open."""
    auth = ap.get("auth") or {}
    password = ap.get("password", auth.get("password"))
    mgmt = str(auth.get("key-management", "psk" if password is not None else "none")).lower()
    if mgmt not in ("none", "psk", "sae"):
        raise ValueError("key-management %s is not WPA personal" % mgmt)
    if mgmt == "none" or password is None:
        return []
    return ["wifi-sec.key-mgmt", "wpa-psk" if mgmt == "psk" else "sae", "wifi-sec.psk", str(password)]


def saved_ssids():
    """The SSIDs of the Wi-Fi connections saved in NetworkManager's own folder."""
    out = nmcli("-t", "-g", "UUID,TYPE,FILENAME", "connection", "show").stdout
    ssids = set()
    for line in out.splitlines():
        parts = line.split(":", 2)
        if len(parts) == 3 and parts[1] in ("802-11-wireless", "wifi") and parts[2].startswith(SAVED):
            ssids.add(nmcli("-g", "802-11-wireless.ssid", "connection", "show", parts[0]).stdout.strip())
    return ssids


def main():
    if os.path.exists(STATE):
        return 0
    try:
        import yaml
        with open(CONFIG) as f:
            cfg = yaml.safe_load(f)
    except FileNotFoundError:
        return done("no %s: nothing to add" % CONFIG)
    except Exception as e:  # a file cloud-init could not read either
        log("cannot read %s: %s" % (CONFIG, e))
        return 1
    wanted = list(networks(cfg))
    if not wanted:
        return done("no Wi-Fi network in %s" % CONFIG)
    try:
        have = saved_ssids()
    except (OSError, RuntimeError) as e:
        log("NetworkManager is not answering: %s" % e)
        return 1
    added, failed = [], 0
    for iface, ssid, ap in wanted:
        if ssid in have:
            log('"%s" already has a saved connection' % ssid)
            continue
        try:
            args = ["connection", "add", "type", "wifi", "ifname", iface, "con-name", ssid,
                    "ssid", ssid, "connection.autoconnect", "yes"]
            if ap.get("hidden"):
                args += ["802-11-wireless.hidden", "yes"]
            args += security(ap)
        except ValueError as e:  # not something Imager writes: no retry
            log('"%s" skipped: %s' % (ssid, e))
            continue
        try:
            nmcli(*args)
        except RuntimeError as e:  # retried at the next boot
            log('"%s": %s' % (ssid, e))
            failed += 1
            continue
        log('added "%s" on %s' % (ssid, iface))
        have.add(ssid)
        added.append(ssid)
    if added:  # NetworkManager would join on its own; this says in the journal whether it could
        r = nmcli("--wait", "45", "connection", "up", added[0], check=False)
        log('"%s": %s' % (added[0], "connected" if r.returncode == 0 else
                           "not connected yet: " + (r.stderr.strip() or "no answer")))
    if failed:
        return 1
    return done("Wi-Fi from %s in place" % CONFIG)


if __name__ == "__main__":
    sys.exit(main())
