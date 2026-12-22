/* src/platform_linux.h: the Wi-Fi interface found in a fake /sys/class/net, the routes that change
 * the network, the kernel or a USB disk answering 501 while the ones that only report stay, the
 * update routes (answering only with HARMONY_LINUX_OTA: tests/run.sh builds this test both ways),
 * the update platform, source and release pages, the hardware capabilities and versions, and every
 * name core's platform.h needs. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
/* the hardware probes look in a fake /dev, /sys/class/bluetooth and /data/harmony, every call */
#define HW_ROOT "/tmp/hng_platform_hw_test"
#define PLATFORM_DEV_DIR HW_ROOT "/dev"
#define PLATFORM_SYS_BT HW_ROOT "/bt"
#define PLATFORM_DATA_DIR HW_ROOT "/data"
#define PLATFORM_CAPS_TTL 0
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

static void sh(const char *cmd) { if (system(cmd) != 0) printf("failed: %s\n", cmd); }

static void hw_tests(void) {
    int tx, rx, rf, bt;
    char buf[96];
    sh("rm -rf " HW_ROOT " && mkdir -p " HW_ROOT "/dev " HW_ROOT "/bt " HW_ROOT "/data " HW_ROOT "/usb1/1-1");
    unsetenv("RF_SPI_DEV"); unsetenv("BT_HCI_DEV");
    setenv("HARMONY_LIRC_TX", HW_ROOT "/dev/lirc-tx", 1);
    setenv("HARMONY_LIRC_RX", HW_ROOT "/dev/lirc-rx", 1);
    platform_hw_capabilities(&tx, &rx, &rf, &bt);
    CHECK(!tx && !rx && !rf && !bt, "nothing there: no IR (HARMONY_LIRC_* name missing devices), RF or Bluetooth");
    CHECK(strcmp(platform_rf_version(buf, sizeof(buf)), "Not detected") == 0, "no radio: Not detected (%s)", buf);
    CHECK(strcmp(platform_bt_version(buf, sizeof(buf)), "Not detected") == 0, "no adapter: Not detected (%s)", buf);

    setenv("HARMONY_LIRC_TX", HW_ROOT "/dev/nothing," HW_ROOT "/dev/lirc-tx", 1);
    sh("touch " HW_ROOT "/dev/lirc-tx " HW_ROOT "/dev/lirc-rx " HW_ROOT "/dev/harmony-rf");
    sh("mkdir -p " HW_ROOT "/bt/hci0 " HW_ROOT "/bt/hci1 && ln -s ../usb1/1-1 " HW_ROOT "/bt/hci1/device");
    platform_hw_capabilities(&tx, &rx, &rf, &bt);
    CHECK(tx && rx && rf && bt, "a named transmitter (second in the list) and receiver, the radio's link, an adapter");
    CHECK(strcmp(platform_rf_version(buf, sizeof(buf)), "nRF52840 dongle") == 0, "a radio, no recorded version (%s)", buf);
    sh("printf '0.1.1\\n' > " HW_ROOT "/data/rf_dongle_version");
    CHECK(strcmp(platform_rf_version(buf, sizeof(buf)), "nRF52840 dongle 0.1.1") == 0, "the recorded version (%s)", buf);
    CHECK(strcmp(platform_bt_version(buf, sizeof(buf)), "BTstack (adapter not found)") == 0,
          "hci0 selected but without a device link (%s)", buf);
    sh("echo 1 > " HW_ROOT "/data/bt_hci_dev.conf");
    CHECK(strcmp(platform_bt_version(buf, sizeof(buf)), "BTstack (hci1, USB)") == 0, "bt_hci_dev.conf 1: hci1 on USB (%s)", buf);
    sh("rm " HW_ROOT "/data/bt_hci_dev.conf");
    setenv("BT_HCI_DEV", "hci1", 1);
    CHECK(strcmp(platform_bt_version(buf, sizeof(buf)), "BTstack (hci1, USB)") == 0, "BT_HCI_DEV hci1 (%s)", buf);
    CHECK(platform_arch(buf, sizeof(buf))[0] && strcmp(buf, "mips (AR9330)") != 0, "the CPU from uname (%s)", buf);
    sh("rm -rf " HW_ROOT);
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

    hw_tests();

    char cmd[128];
    snprintf(cmd, sizeof(cmd), "rm -rf '%s'", s_root);
    if (system(cmd) != 0) printf("cleanup failed\n");
    printf(s_fail ? "[-] test_platform_linux FAILED\n" : "[+] test_platform_linux passed\n");
    return s_fail;
}
