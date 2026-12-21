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

#include <dirent.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>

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

#endif /* HARMONY_NG_LINUX_PLATFORM_H */
