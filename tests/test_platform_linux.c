/* src/platform_linux.h: the Wi-Fi interface found in a fake /sys/class/net, the routes that change
 * the network, the kernel or a USB disk answering 501 while the ones that only report stay, the
 * update routes (answering only with HARMONY_LINUX_OTA: tests/run.sh builds this test both ways),
 * the update platform, source and release pages, and every name core's platform.h needs. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "platform_linux.h"

static int s_fail;
#define CHECK(cond, ...) do { if (!(cond)) { printf("[-] FAIL: " __VA_ARGS__); printf("\n"); s_fail = 1; } else { printf("  ok  " __VA_ARGS__); printf("\n"); } } while (0)

static char s_root[64];

static void mk(const char *rel) {
    char cmd[300];
    snprintf(cmd, sizeof(cmd), "mkdir -p '%s/%s'", s_root, rel);
    if (system(cmd) != 0) printf("mkdir failed: %s\n", rel);
}

static const char *iface(void) {
    static char out[32];
    return platform_wifi_iface_in(s_root, out, sizeof(out));
}

int main(void) {
    snprintf(s_root, sizeof(s_root), "/tmp/hng_platform_test_%d", (int)getpid());
    mk("lo");
    printf("[-] platform %s, plugins %s\n", PLATFORM_NAME, PLATFORM_PLUGIN_ABI);
    CHECK(PLATFORM_OS_MANAGED == 1, "the OS owns the network, clock and updates");
    CHECK(strncmp(PLATFORM_PLUGIN_ABI, "linux-", 6) == 0, "plugins must be built for Linux, not the Hub");
    CHECK(strcmp(PLATFORM_OTA_PLATFORM, PLATFORM_PLUGIN_ABI) == 0, "updates are for this CPU's Linux build (%s)", PLATFORM_OTA_PLATFORM);
    CHECK(strcmp(PLATFORM_OTA_DEFAULT_URL, "https://raw.githubusercontent.com/" HARMONY_LINUX_REPO "/ota/" PLATFORM_PLUGIN_ABI) == 0,
          "the update source is this platform's folder of the ota branch (%s)", PLATFORM_OTA_DEFAULT_URL);
    CHECK(strcmp(PLATFORM_OTA_RELEASES_URL, "https://github.com/" HARMONY_LINUX_REPO "/releases") == 0,
          "the release pages are the repository's (%s)", PLATFORM_OTA_RELEASES_URL);

    CHECK(strcmp(iface(), "wlan0") == 0, "no adapter at all: wlan0");
    mk("docker0");    /* a bridge: no device link */
    mk("eth0/device");
    CHECK(strcmp(iface(), "eth0") == 0, "no wireless adapter: the first real one (%s)", iface());
    mk("wlan1/wireless");
    mk("wlan1/device");
    mk("wlan0/wireless");
    mk("wlan0/device");
    CHECK(strcmp(iface(), "wlan0") == 0, "the first wireless adapter by name (%s)", iface());
    char small[4];
    platform_wifi_iface_in(s_root, small, sizeof(small));
    CHECK(strcmp(small, "wla") == 0, "a short buffer gets a cut, terminated name");

    const char *off[][2] = {
        {"GET", "/api/wifi-scan"}, {"POST", "/api/wifi-test"}, {"POST", "/api/wifi-forget"},
        {"POST", "/api/wifi-country"}, {"POST", "/api/wifi-save"}, {"POST", "/wifi"},
        {"POST", "/api/ethernet-save"}, {"POST", "/ethernet"}, {"GET", "/api/kernel-packages"},
        {"POST", "/api/kernel-packages"}, {"GET", "/api/update-dev-builds"}, {"POST", "/api/usb-storage"},
    };
    int n_off = 0;
    for (size_t i = 0; i < sizeof(off) / sizeof(off[0]); i++) n_off += platform_route_unavailable(off[i][0], off[i][1]);
    CHECK(n_off == (int)(sizeof(off) / sizeof(off[0])), "network, kernel, development build and USB disk changes answer 501 (%d)", n_off);
    int n_upd = platform_route_unavailable("POST", "/api/update-check") + platform_route_unavailable("POST", "/api/update-apply") +
                platform_route_unavailable("POST", "/api/update-channel") + platform_route_unavailable("GET", "/api/update-check-state");
#ifdef HARMONY_LINUX_OTA
    CHECK(n_upd == 0, "with online updates the update routes answer (update.sh)");
#else
    CHECK(n_upd == 4, "without online updates the update routes answer 501 (%d)", n_upd);
#endif
    CHECK(!platform_route_unavailable("GET", "/api/network-status") && !platform_route_unavailable("GET", "/api/usb-storage") &&
          !platform_route_unavailable("GET", "/api/update-status"), "the routes that only report stay");
    CHECK(!platform_route_unavailable("POST", "/api/ir-send") && !platform_route_unavailable("GET", "/api/status") &&
          !platform_route_unavailable("POST", "/api/wifi-save/x"), "other routes stay, matched exactly");

    char cmd[128];
    snprintf(cmd, sizeof(cmd), "rm -rf '%s'", s_root);
    if (system(cmd) != 0) printf("cleanup failed\n");
    printf(s_fail ? "[-] test_platform_linux FAILED\n" : "[+] test_platform_linux passed\n");
    return s_fail;
}
