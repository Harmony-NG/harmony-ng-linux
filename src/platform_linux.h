#ifndef HARMONY_NG_LINUX_PLATFORM_H
#define HARMONY_NG_LINUX_PLATFORM_H

/* harmony-ng-linux's answers to core's platform hooks (core/payload/source/platform.h), given to
 * the build with -DHARMONY_PLATFORM_OVERRIDE (build.sh). Must define everything core's Hub branch
 * of platform.h defines.
 *
 * On a Linux system the operating system owns the network (Wi-Fi, Ethernet, the hostname), the
 * clock, the kernel and a factory reset: hub_daemon leaves them alone, and the API routes that
 * would change them answer 501. harmony-ng's own updates work as on a Hub, with install/update.sh
 * (/data/harmony/update.sh) in place of the Hub's, when the build has them (HARMONY_LINUX_OTA,
 * below). Everything else (activities, devices, IR, Bluetooth, plugins, the web UI) is the same as
 * on a Hub. */

#include <ctype.h>
#include <dirent.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#ifdef __linux__
#include <linux/lirc.h>
#endif

#define PLATFORM_NAME "linux"
#define PLATFORM_OS_MANAGED 1

/* Plugins with binaries of their own are built for the Hub (MIPS, "v4"/"v4-time64"): they cannot
 * run here. Only "any" plugins (shell only), or ones built for this CPU, are accepted. */
#if defined(__aarch64__)
#define PLATFORM_PLUGIN_ABI "linux-arm64"
#elif defined(__arm__)
#define PLATFORM_PLUGIN_ABI "linux-armhf"
#elif defined(__x86_64__)
#define PLATFORM_PLUGIN_ABI "linux-x86_64"
#else
#define PLATFORM_PLUGIN_ABI "linux-other"
#endif

/* Online updates (core's ota_source.h; build.sh sets these):
 *   HARMONY_LINUX_REPO     the repository the build comes from (owner/name, from $GITHUB_REPOSITORY
 *                          in CI): its ota branch and release pages
 *   HARMONY_LINUX_OTA      1 when core takes a host build's update platform, source and release
 *                          number (harmony-ng#934 and #960): the update routes then answer
 *   PLATFORM_OTA_REVISION  this release's number on its core version ("2" for v4.0.1-2), from a
 *                          release tag; none between releases
 * A signed manifest must name this platform, so this build installs only harmony-ng-linux packages
 * for its own CPU, and a Hub never installs them. The source is this platform's folder of the ota
 * branch, which a release publishes (tools/ota-publish.sh); update.sh asks hub_ota_verify for it. */
#ifndef HARMONY_LINUX_REPO
#define HARMONY_LINUX_REPO "Harmony-NG/harmony-ng-linux"
#endif
#define PLATFORM_OTA_PLATFORM PLATFORM_PLUGIN_ABI
#define PLATFORM_OTA_DEFAULT_URL "https://raw.githubusercontent.com/" HARMONY_LINUX_REPO "/ota/" PLATFORM_PLUGIN_ABI
#define PLATFORM_OTA_RELEASES_URL "https://github.com/" HARMONY_LINUX_REPO "/releases"

#ifndef PLATFORM_SYS_NET
#define PLATFORM_SYS_NET "/sys/class/net"
#endif

/* The first wireless interface in sysdir (by name, so wlan0 before wlan1), else the first real
 * adapter other than lo, else "wlan0", into out. Its MAC is the hub_id. Returns out. */
static inline const char *platform_wifi_iface_in(const char *sysdir, char *out, size_t out_len) {
    char best_wifi[32] = "", best_any[32] = "";
    DIR *d = opendir(sysdir);
    if (d) {
        struct dirent *de;
        while ((de = readdir(d)) != NULL) {
            const char *n = de->d_name;
            size_t nlen = strlen(n);
            if (n[0] == '.' || strcmp(n, "lo") == 0 || nlen >= sizeof(best_wifi)) continue;
            char p[300];
            struct stat st;
            snprintf(p, sizeof(p), "%s/%s/wireless", sysdir, n);
            if (stat(p, &st) == 0) {
                if (!best_wifi[0] || strcmp(n, best_wifi) < 0) memcpy(best_wifi, n, nlen + 1);
                continue;
            }
            snprintf(p, sizeof(p), "%s/%s/device", sysdir, n); /* a real adapter, not a bridge or a veth */
            if (stat(p, &st) == 0 && (!best_any[0] || strcmp(n, best_any) < 0))
                memcpy(best_any, n, nlen + 1);
        }
        closedir(d);
    }
    snprintf(out, out_len, "%s", best_wifi[0] ? best_wifi : best_any[0] ? best_any : "wlan0");
    return out;
}

static inline const char *platform_wifi_iface(char *out, size_t out_len) {
    return platform_wifi_iface_in(PLATFORM_SYS_NET, out, out_len);
}

/* The routes that change what the operating system owns: 1 (the caller answers 501). GET
 * /api/network-status, /api/usb-storage and /api/update-status stay: they only report. The update
 * routes answer when the build has online updates (HARMONY_LINUX_OTA, update.sh), but never the
 * development builds: a Linux build has no development channel. A factory reset is turned away by
 * hub_daemon itself (PLATFORM_OS_MANAGED). */
static inline int platform_route_unavailable(const char *method, const char *path) {
    static const char *const any_method[] = {
        "/api/wifi-scan", "/api/wifi-test", "/api/wifi-forget", "/api/wifi-country", "/api/wifi-save", "/wifi",
        "/api/ethernet-save", "/ethernet",   /* network_manager.sh */
        "/api/kernel-packages",              /* the Hub's kernel modules */
        "/api/update-dev-builds",            /* development builds: Hub firmware only */
#ifndef HARMONY_LINUX_OTA
        "/api/update-check", "/api/update-check-state", "/api/update-channel",
        "/api/update-apply",                 /* no online updates in this build */
#endif
        NULL
    };
    for (int i = 0; any_method[i]; i++) {
        if (strcmp(path, any_method[i]) == 0) return 1;
    }
    /* scan, setup or disable of a USB disk: usb_storage.sh moves the Hub's flash data to it */
    if (strcmp(path, "/api/usb-storage") == 0 && strcmp(method, "GET") != 0) return 1;
    return 0;
}

/* ---- The hardware and versions /api/system-info and /api/update-status report ---- */

#define PLATFORM_HAS_HW_CAPABILITIES 1
#define PLATFORM_HAS_RF_VERSION 1
#define PLATFORM_HAS_BT_VERSION 1

/* where the probes look (tests point them at a fake tree: plain strings, not only literals) */
#ifndef PLATFORM_DEV_DIR
#define PLATFORM_DEV_DIR "/dev"
#endif
#ifndef PLATFORM_SYS_BT
#define PLATFORM_SYS_BT "/sys/class/bluetooth"
#endif
#ifndef PLATFORM_DATA_DIR
#define PLATFORM_DATA_DIR "/data/harmony"
#endif
/* how long a capability probe holds (system-info polled by the web UI opens every /dev/lirc*) */
#ifndef PLATFORM_CAPS_TTL
#define PLATFORM_CAPS_TTL 30
#endif

/* 1 when one of a comma-separated list of paths exists */
static inline int platform_any_path_(const char *list) {
    char buf[256];
    snprintf(buf, sizeof(buf), "%s", list);
    for (char *save = NULL, *p = strtok_r(buf, ",", &save); p; p = strtok_r(NULL, ",", &save)) {
        while (*p == ' ') p++;
        if (*p && access(p, F_OK) == 0) return 1;
    }
    return 0;
}

/* IR send and learn as ir_lirc.c finds them: HARMONY_LIRC_TX / HARMONY_LIRC_RX when set (and the
 * device they name is there), else a /dev/lirc* that can send / receive. ir_lirc.c runs in
 * hub_daemon too, so these variables are the ones it uses. The probe opens every /dev/lirc*,
 * including those ir_lirc.c holds, on purpose: read-only, non-blocking and only for
 * LIRC_GET_FEATURES, which an rc-core device allows while it is open elsewhere. */
static inline void platform_probe_lirc_(int *tx, int *rx) {
    const char *env_tx = getenv("HARMONY_LIRC_TX"), *env_rx = getenv("HARMONY_LIRC_RX");
    int want_tx = !(env_tx && env_tx[0]), want_rx = !(env_rx && env_rx[0]);
    *tx = want_tx ? 0 : platform_any_path_(env_tx);
    *rx = want_rx ? 0 : platform_any_path_(env_rx);
    if (!want_tx && !want_rx) return;
    DIR *d = opendir(PLATFORM_DEV_DIR);
    if (!d) return;
    struct dirent *de;
    while ((de = readdir(d)) != NULL && ((want_tx && !*tx) || (want_rx && !*rx))) {
        if (strncmp(de->d_name, "lirc", 4) != 0 || !isdigit((unsigned char)de->d_name[4])) continue;
        char path[300];
        snprintf(path, sizeof(path), "%s/%s", PLATFORM_DEV_DIR, de->d_name);
#if defined(__linux__) && defined(LIRC_GET_FEATURES)
        int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        unsigned int feats = 0;
        if (ioctl(fd, LIRC_GET_FEATURES, &feats) == 0) {
            if (want_tx && (feats & LIRC_CAN_SEND_PULSE)) *tx = 1;
            if (want_rx && (feats & LIRC_CAN_REC_MODE2)) *rx = 1;
        }
        close(fd);
#endif
    }
    closedir(d);
}

/* any hciN in /sys/class/bluetooth */
static inline int platform_has_bt_(void) {
    DIR *d = opendir(PLATFORM_SYS_BT);
    if (!d) return 0;
    int found = 0;
    struct dirent *de;
    while ((de = readdir(d)) != NULL && !found)
        found = strncmp(de->d_name, "hci", 3) == 0 && isdigit((unsigned char)de->d_name[3]);
    closedir(d);
    return found;
}

/* the RF radio: the udev rule's link, which hub_rf.service hands hub_rf as RF_SPI_DEV. Not
 * RF_SPI_DEV itself: that is set for hub_rf, and this runs in hub_daemon. */
static inline int platform_has_rf_(void) {
    char path[300];
    snprintf(path, sizeof(path), "%s/harmony-rf", PLATFORM_DEV_DIR);
    return access(path, F_OK) == 0;
}

/* One cache per translation unit that calls this (static in a static inline function), read and
 * written by HTTP worker threads without a lock. Harmless: a torn read only gives a stale answer,
 * and the next probe fixes it. */
static inline void platform_hw_capabilities(int *ir_tx, int *ir_rx, int *rf, int *bt) {
    static time_t at;
    static int c_tx, c_rx, c_rf, c_bt;
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    if (!at || now.tv_sec - at >= PLATFORM_CAPS_TTL || PLATFORM_CAPS_TTL == 0) {
        platform_probe_lirc_(&c_tx, &c_rx);
        c_rf = platform_has_rf_();
        c_bt = platform_has_bt_();
        at = now.tv_sec ? now.tv_sec : 1;
    }
    if (ir_tx) *ir_tx = c_tx;
    if (ir_rx) *ir_rx = c_rx;
    if (rf) *rf = c_rf;
    if (bt) *bt = c_bt;
}

/* The dongle's firmware version as hub_rf.service last read it (flash_rf_dongle.sh
 * --record-version), else what is plugged in */
static inline const char *platform_rf_version(char *out, size_t out_len) {
    char buf[64] = "", path[300];
    snprintf(path, sizeof(path), "%s/rf_dongle_version", PLATFORM_DATA_DIR);
    FILE *f = fopen(path, "re");
    if (f) {
        if (!fgets(buf, sizeof(buf), f)) buf[0] = '\0';
        fclose(f);
        buf[strcspn(buf, "\r\n")] = '\0';
    }
    if (buf[0]) snprintf(out, out_len, "nRF52840 dongle %s", buf);
    else snprintf(out, out_len, "%s", platform_has_rf_() ? "nRF52840 dongle" : "Not detected");
    return out;
}

/* 1 when a sysfs device path runs through a USB bus (".../usb1/1-1/1-1:1.0"), not, for example,
 * a UART (".../serial0/serial0-0") */
static inline int platform_on_usb_(const char *path) {
    for (const char *p = path; (p = strstr(p, "/usb")) != NULL; p += 4)
        if (isdigit((unsigned char)p[4])) return 1;
    return 0;
}

/* The adapter hub_btstack takes, from /data/harmony/bt_hci_dev.conf (else hci0), and its bus.
 * BT_HCI_DEV set for hub_btstack alone (a drop-in) is not seen here, in hub_daemon: the file is
 * the setting that both read (docs/other-boards.md). */
static inline const char *platform_bt_version(char *out, size_t out_len) {
    char raw[32] = "", hci[16], path[300], *real;
    snprintf(path, sizeof(path), "%s/bt_hci_dev.conf", PLATFORM_DATA_DIR);
    FILE *f = fopen(path, "re");
    if (f) {
        if (!fgets(raw, sizeof(raw), f)) raw[0] = '\0';
        fclose(f);
        raw[strcspn(raw, "\r\n \t")] = '\0';
    }
    const char *src = raw[0] ? raw : "hci0";
    if (strncmp(src, "hci", 3) == 0) src += 3;
    snprintf(hci, sizeof(hci), "hci%d", isdigit((unsigned char)src[0]) ? atoi(src) : 0);
    /* the device link names only the parent ("../../../1-1.3:1.0"): the bus is in its real path */
    snprintf(path, sizeof(path), "%s/%s/device", PLATFORM_SYS_BT, hci);
    if ((real = realpath(path, NULL)) == NULL) {
        snprintf(out, out_len, "%s", platform_has_bt_() ? "BTstack (adapter not found)" : "Not detected");
        return out;
    }
    snprintf(out, out_len, "BTstack (%s, %s)", hci, platform_on_usb_(real) ? "USB" : "internal");
    free(real);
    return out;
}

/* platform_arch: core's default (uname) */

#endif /* HARMONY_NG_LINUX_PLATFORM_H */
