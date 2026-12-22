/* hub_ota_verify: the signed-manifest check of install/update.sh, the Linux counterpart of the Hub's
 * "hub_util ota-verify" (core/payload/source/hub_util.c), built from core's own ota_verify.c.
 *
 *   hub_ota_verify <manifest.json> <manifest.json.sig> [key=path ...]
 *   hub_ota_verify --platform | --source | --releases
 *
 * Verifies the Ed25519 signature of the manifest with the keys built in (core's release keys and,
 * with -DOTA_EXTRA_PUBKEY, harmony-ng-linux's own, src/ota_pubkey.txt), and that it is for this
 * platform (HARMONY_OTA_PLATFORM: linux-<arch>, from src/platform_linux.h), then the SHA-256 of each
 * named file against its manifest entry. Prints the release and exits 0; prints the reason and
 * exits 1 otherwise (2: bad arguments). update.sh installs nothing without it. Development builds
 * are refused: a Linux build has no development channel.
 *
 * The release is the manifest's "release" (x.y.z-N: harmony-ng-linux's release N of core x.y.z),
 * which must start with its "version" (x.y.z, the core version: core's ota_manifest_version()
 * takes digits and dots only); a manifest without it is its version's.
 *
 * --platform, --source and --releases print this build's update platform, default update source
 * (this platform's folder of the ota branch) and release pages, for update.sh. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "cJSON.h"
#include "ota_verify.h"

#ifdef HARMONY_LINUX_OTA
/* The manifest's "release" when it is "<version>-<digits>", into out; else version itself */
static void manifest_release(const char *manifest, const char *version, char *out, size_t out_sz) {
    snprintf(out, out_sz, "%s", version);
    cJSON *root = cJSON_Parse(manifest);
    if (!root) return;
    cJSON *r = cJSON_GetObjectItemCaseSensitive(root, "release");
    if (cJSON_IsString(r) && r->valuestring) {
        const char *s = r->valuestring;
        size_t vl = strlen(version);
        if (strncmp(s, version, vl) == 0 && s[vl] == '-' && s[vl + 1] && strspn(s + vl + 1, "0123456789") == strlen(s + vl + 1) &&
            strlen(s) < out_sz)
            snprintf(out, out_sz, "%s", s);
    }
    cJSON_Delete(root);
}
#endif

int main(int argc, char **argv) {
#ifndef HARMONY_LINUX_OTA
    /* core without a host build's update platform and release number (harmony-ng#934, #960):
     * build.sh leaves online updates out, and nothing is accepted */
    (void)argc;
    (void)argv;
    fprintf(stderr, "hub_ota_verify: this build has no online updates (core too old): no update is accepted\n");
    return 1;
#else
    if (strncmp(HARMONY_OTA_PLATFORM, "linux-", 6) != 0) {
        fprintf(stderr, "hub_ota_verify: core gives no Linux update platform (%s): no update is accepted\n", HARMONY_OTA_PLATFORM);
        return 1;
    }
    if (argc == 2 && strcmp(argv[1], "--platform") == 0) {
        printf("%s\n", HARMONY_OTA_PLATFORM);
        return 0;
    }
    if (argc == 2 && strcmp(argv[1], "--source") == 0) {
        printf("%s\n", HARMONY_OTA_DEFAULT_URL);
        return 0;
    }
    if (argc == 2 && strcmp(argv[1], "--releases") == 0) {
        printf("%s\n", PLATFORM_OTA_RELEASES_URL);
        return 0;
    }
    if (argc < 3) {
        fprintf(stderr, "usage: hub_ota_verify <manifest> <signature> [key=path ...] | --platform | --source | --releases\n");
        return 2;
    }
    char err[160];
    int klass = OTA_CLASS_NONE;
    ota_channel_t stable;
    ota_channel_set_stable(&stable);
    char *manifest = ota_load_signed_manifest_class(argv[1], argv[2], &stable, &klass, err, sizeof(err));
    if (!manifest) {
        fprintf(stderr, "hub_ota_verify: %s\n", err);
        return 1;
    }
    char version[32];
    if (ota_manifest_version(manifest, version, sizeof(version)) != 0) {
        fprintf(stderr, "hub_ota_verify: manifest has no valid version\n");
        free(manifest);
        return 1;
    }
    for (int i = 3; i < argc; i++) {
        char spec[512];
        snprintf(spec, sizeof(spec), "%s", argv[i]);
        char *eq = strchr(spec, '=');
        if (!eq || eq == spec || !eq[1]) {
            fprintf(stderr, "hub_ota_verify: bad file argument '%s' (want key=path)\n", argv[i]);
            free(manifest);
            return 2;
        }
        *eq = '\0';
        if (ota_manifest_check_file(manifest, spec, eq + 1, err, sizeof(err)) != 0) {
            fprintf(stderr, "hub_ota_verify: %s\n", err);
            free(manifest);
            return 1;
        }
    }
    char release[48];
    manifest_release(manifest, version, release, sizeof(release));
    free(manifest);
    printf("%s\n", release);
    return 0;
#endif
}
