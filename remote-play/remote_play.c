/* PS5 Remote Play for a Harmony screen remote: the picture for harmony_video.py, and the controller.
 *
 *   remote_play register HOST ACCOUNT_ID PIN   once: PIN from the PS5's Settings, System, Remote Play,
 *                                              Link Device; ACCOUNT_ID is the PSN account id in base64
 *   remote_play import HOST < FILE             in its place: the registration of the plugin ps5-remote, a file
 *                                              cred-HOST.json in the Hub's plugin-data/ps5-remote
 *   remote_play stream                         the picture as H.264 on stdout, until stdout closes. Wakes
 *                                              the PS5 from rest mode
 *   remote_play key NAME [down|up]             a controller button of the running stream (default: a tap)
 *
 * The console's keys are kept in /etc/harmony-remote-play (mode 0600, REMOTE_PLAY_KEYS). Uses chiaki-ng's
 * library, so this program is under its licence:
 * SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
 */
#include <chiaki/base64.h>
#include <chiaki/common.h>
#include <chiaki/discovery.h>
#include <chiaki/regist.h>
#include <chiaki/session.h>

#include <errno.h>
#include <fcntl.h>
#include <json-c/json.h>
#include <netdb.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#define SOCKET_PATH "/run/harmony-remote-play.sock"
#define TAP_MS 80

struct keys { /* the file, written and read on this machine only */
    char magic[8];
    char host[64];
    char regist_key[CHIAKI_SESSION_AUTH_SIZE];
    uint8_t morning[0x10];
};
#define MAGIC "HNGRP1\n"

static ChiakiLog s_log;
static pthread_mutex_t s_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t s_cond = PTHREAD_COND_INITIALIZER;
static int s_done; /* 1: ended (error), 2: succeeded */
static bool s_connected;
static struct keys s_keys;

static void log_line(ChiakiLogLevel level, const char *msg, void *user) {
    (void)level; (void)user;
    fprintf(stderr, "%s\n", msg); /* stdout is the picture */
}

static void finish(int how) {
    pthread_mutex_lock(&s_lock);
    if (!s_done) s_done = how;
    pthread_cond_broadcast(&s_cond);
    pthread_mutex_unlock(&s_lock);
}

static int wait_done(void) {
    pthread_mutex_lock(&s_lock);
    while (!s_done) pthread_cond_wait(&s_cond, &s_lock);
    int how = s_done;
    pthread_mutex_unlock(&s_lock);
    return how;
}

static const char *keys_path(void) {
    const char *p = getenv("REMOTE_PLAY_KEYS");
    return p ? p : "/etc/harmony-remote-play";
}

static int keys_save(void) {
    int fd = open(keys_path(), O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0600);
    bool ok = fd >= 0 && fchmod(fd, 0600) == 0 && write(fd, &s_keys, sizeof(s_keys)) == (ssize_t)sizeof(s_keys);
    if (fd >= 0 && close(fd) != 0) ok = false;
    if (!ok) perror(keys_path());
    return ok ? 0 : 1;
}

static int keys_load(void) {
    int fd = open(keys_path(), O_RDONLY);
    struct stat st;
    bool ok = fd >= 0 && fstat(fd, &st) == 0 && !(st.st_mode & 077) &&
              read(fd, &s_keys, sizeof(s_keys)) == (ssize_t)sizeof(s_keys) && memcmp(s_keys.magic, MAGIC, 8) == 0 &&
              memchr(s_keys.host, 0, sizeof(s_keys.host));
    if (fd >= 0) close(fd);
    if (!ok) fprintf(stderr, "%s: no usable registration (mode 0600?): run \"register\" first\n", keys_path());
    return ok ? 0 : 1;
}

static void on_regist(ChiakiRegistEvent *e, void *user) {
    (void)user;
    if (e->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS) {
        memcpy(s_keys.regist_key, e->registered_host->rp_regist_key, sizeof(s_keys.regist_key));
        memcpy(s_keys.morning, e->registered_host->rp_key, sizeof(s_keys.morning));
    }
    finish(e->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS ? 2 : 1);
}

static int do_register(const char *host, const char *account, const char *pin) {
    ChiakiRegistInfo info = { .target = CHIAKI_TARGET_PS5_1, .host = host };
    size_t n = sizeof(info.psn_account_id);
    char *end;
    unsigned long p = strtoul(pin, &end, 10);
    if (chiaki_base64_decode(account, strlen(account), info.psn_account_id, &n) != CHIAKI_ERR_SUCCESS ||
        n != sizeof(info.psn_account_id) || strlen(pin) != 8 || *end || strlen(host) >= sizeof(s_keys.host)) {
        fprintf(stderr, "ACCOUNT_ID is 8 bytes in base64, PIN 8 digits\n");
        return 1;
    }
    info.pin = (uint32_t)p;
    memcpy(s_keys.magic, MAGIC, 8);
    snprintf(s_keys.host, sizeof(s_keys.host), "%s", host);
    ChiakiRegist regist;
    if (chiaki_regist_start(&regist, &s_log, &info, on_regist, NULL) != CHIAKI_ERR_SUCCESS) return 1;
    int how = wait_done();
    chiaki_regist_stop(&regist);
    chiaki_regist_fini(&regist);
    if (how != 2) {
        fprintf(stderr, "the PS5 refused the registration\n");
        return 1;
    }
    return keys_save();
}

static int do_import(const char *host) {
    char buf[2048];
    size_t n = fread(buf, 1, sizeof(buf) - 1, stdin);
    buf[n] = 0;
    json_object *o = json_tokener_parse(buf), *k = NULL, *m = NULL;
    json_object_object_get_ex(o, "regist_key", &k);
    json_object_object_get_ex(o, "morning", &m);
    const char *key = k ? json_object_get_string(k) : "", *hex = m ? json_object_get_string(m) : "";
    if (strlen(key) < 1 || strlen(key) > sizeof(s_keys.regist_key) || strlen(hex) != 32 ||
        strspn(hex, "0123456789abcdefABCDEF") != 32 || strlen(host) >= sizeof(s_keys.host)) {
        fprintf(stderr, "no registration (regist_key, morning) on the standard input\n");
        return 1;
    }
    memcpy(s_keys.magic, MAGIC, 8);
    snprintf(s_keys.host, sizeof(s_keys.host), "%s", host);
    memcpy(s_keys.regist_key, key, strlen(key));
    for (int i = 0; i < 16; i++) sscanf(hex + 2 * i, "%2hhx", &s_keys.morning[i]);
    json_object_put(o);
    return keys_save();
}

/* the status code of the PS5: 200 on, 620 in rest mode, 0 no answer */
static int ps5_status(void) {
    static const char ask[] = "SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00030010\n";
    struct addrinfo hints = { .ai_socktype = SOCK_DGRAM }, *a = NULL;
    struct timeval tv = { .tv_sec = 1 };
    char buf[1024];
    int code = 0;
    if (getaddrinfo(s_keys.host, "9302", &hints, &a) != 0) return 0;
    int fd = socket(a->ai_family, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd >= 0 && connect(fd, a->ai_addr, a->ai_addrlen) == 0 &&
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv)) == 0 && send(fd, ask, sizeof(ask), 0) > 0) {
        ssize_t n = recv(fd, buf, sizeof(buf) - 1, 0);
        buf[n > 0 ? n : 0] = 0;
        if (sscanf(buf, "HTTP/1.1 %d", &code) != 1) code = 0;
    }
    if (fd >= 0) close(fd);
    freeaddrinfo(a);
    return code;
}

static bool ps5_wake(void) {
    char key[sizeof(s_keys.regist_key) + 1] = { 0 };
    memcpy(key, s_keys.regist_key, sizeof(s_keys.regist_key));
    time_t end = time(NULL) + 60;
    int silent = 0;
    bool waking = false;
    for (;;) {
        int code = ps5_status();
        if (code == 200) return true;
        silent = code ? 0 : silent + 1;
        if (time(NULL) > end || silent > (waking ? 20 : 4)) break; /* as it wakes it is silent for a while */
        if (code == 620)
            waking = chiaki_discovery_wakeup(&s_log, NULL, s_keys.host, strtoull(key, NULL, 16), true) == CHIAKI_ERR_SUCCESS || waking;
        sleep(1);
    }
    fprintf(stderr, "the PS5 does not answer: off, or not in rest mode with \"stay connected to the internet\"\n");
    return false;
}

#define LSTICK_LEFT  (1u << 28)
#define LSTICK_RIGHT (1u << 29)
#define LSTICK_UP    (1u << 30)
#define LSTICK_DOWN  (1u << 31)

static const struct { const char *name; uint32_t bit; } BUTTONS[] = {
    { "cross", CHIAKI_CONTROLLER_BUTTON_CROSS }, { "circle", CHIAKI_CONTROLLER_BUTTON_MOON },
    { "square", CHIAKI_CONTROLLER_BUTTON_BOX }, { "triangle", CHIAKI_CONTROLLER_BUTTON_PYRAMID },
    { "left", CHIAKI_CONTROLLER_BUTTON_DPAD_LEFT }, { "right", CHIAKI_CONTROLLER_BUTTON_DPAD_RIGHT },
    { "up", CHIAKI_CONTROLLER_BUTTON_DPAD_UP }, { "down", CHIAKI_CONTROLLER_BUTTON_DPAD_DOWN },
    { "l1", CHIAKI_CONTROLLER_BUTTON_L1 }, { "r1", CHIAKI_CONTROLLER_BUTTON_R1 },
    { "l3", CHIAKI_CONTROLLER_BUTTON_L3 }, { "r3", CHIAKI_CONTROLLER_BUTTON_R3 },
    { "options", CHIAKI_CONTROLLER_BUTTON_OPTIONS }, { "create", CHIAKI_CONTROLLER_BUTTON_SHARE },
    { "touchpad", CHIAKI_CONTROLLER_BUTTON_TOUCHPAD }, { "ps", CHIAKI_CONTROLLER_BUTTON_PS },
    { "l2", CHIAKI_CONTROLLER_ANALOG_BUTTON_L2 }, { "r2", CHIAKI_CONTROLLER_ANALOG_BUTTON_R2 },
    { "lstick_left", LSTICK_LEFT }, { "lstick_right", LSTICK_RIGHT },
    { "lstick_up", LSTICK_UP }, { "lstick_down", LSTICK_DOWN },
};
#define BUTTON_COUNT (sizeof(BUTTONS) / sizeof(BUTTONS[0]))

static uint32_t button_bit(const char *name) {
    for (size_t i = 0; i < BUTTON_COUNT; i++)
        if (strcmp(name, BUTTONS[i].name) == 0) return BUTTONS[i].bit;
    return 0;
}

static void send_buttons(ChiakiSession *s, uint32_t held) {
    ChiakiControllerState st;
    chiaki_controller_state_set_idle(&st);
    st.buttons = held & 0xFFFF;
    st.l2_state = held & CHIAKI_CONTROLLER_ANALOG_BUTTON_L2 ? 0xFF : 0;
    st.r2_state = held & CHIAKI_CONTROLLER_ANALOG_BUTTON_R2 ? 0xFF : 0;
    st.left_x = (int16_t)((held & LSTICK_RIGHT ? 32767 : 0) - (held & LSTICK_LEFT ? 32767 : 0));
    st.left_y = (int16_t)((held & LSTICK_DOWN ? 32767 : 0) - (held & LSTICK_UP ? 32767 : 0));
    chiaki_session_set_controller_state(s, &st);
}

/* "NAME", "NAME down" or "NAME up" datagrams of "remote_play key" */
static void *key_worker(void *arg) {
    ChiakiSession *s = arg;
    struct sockaddr_un a = { .sun_family = AF_UNIX, .sun_path = SOCKET_PATH };
    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    unlink(SOCKET_PATH);
    mode_t old = umask(077);
    bool bound = fd >= 0 && bind(fd, (struct sockaddr *)&a, sizeof(a)) == 0;
    int err = errno;
    umask(old);
    if (!bound) {
        fprintf(stderr, "%s: %s\n", SOCKET_PATH, strerror(err));
        if (fd >= 0) close(fd);
        return NULL;
    }
    uint32_t held = 0;
    char line[64];
    ssize_t n;
    while ((n = recv(fd, line, sizeof(line) - 1, 0)) >= 0) {
        line[n] = 0;
        char *how = strchr(line, ' ');
        if (how) *how++ = 0;
        uint32_t bit = button_bit(line);
        if (!bit) continue;
        if (!how || strcmp(how, "up") != 0) send_buttons(s, held |= bit);
        if (!how) usleep(TAP_MS * 1000);
        if (!how || strcmp(how, "up") == 0) send_buttons(s, held &= ~bit);
    }
    return NULL;
}

static bool on_video(uint8_t *buf, size_t size, int32_t lost, bool recovered, void *user) {
    (void)user;
    if (lost > 0 && !recovered)
        fprintf(stderr, "video packet loss: %d (unrecovered)\n", (int)lost);
    while (size > 0) {
        ssize_t n = write(STDOUT_FILENO, buf, size);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) {
            finish(n < 0 && errno == EPIPE ? 2 : 1); /* EPIPE: harmony_video.py ended the picture */
            break;
        }
        buf += n;
        size -= (size_t)n;
    }
    return true;
}

static void on_event(ChiakiEvent *e, void *user) {
    (void)user;
    if (e->type == CHIAKI_EVENT_CONNECTED) {
        s_connected = true;
    } else if (e->type == CHIAKI_EVENT_LOGIN_PIN_REQUEST) {
        fprintf(stderr, "the PS5 user has a login PIN: not supported\n");
        finish(1);
    } else if (e->type == CHIAKI_EVENT_QUIT) {
        fprintf(stderr, "Remote Play ended: %s\n", chiaki_quit_reason_string(e->quit.reason));
        finish(chiaki_quit_reason_is_error(e->quit.reason) ? 1 : 2);
    }
}

static int do_stream(void) {
    if (keys_load() != 0 || !ps5_wake()) return 1;
    ChiakiConnectInfo info = { .ps5 = true, .host = s_keys.host, .video_profile_auto_downgrade = true,
                               .audio_video_disabled = CHIAKI_AUDIO_DISABLED, .packet_loss_max = 0.05 };
    memcpy(info.regist_key, s_keys.regist_key, sizeof(info.regist_key));
    memcpy(info.morning, s_keys.morning, sizeof(info.morning));
    chiaki_connect_video_profile_preset(&info.video_profile, CHIAKI_VIDEO_RESOLUTION_PRESET_360p, CHIAKI_VIDEO_FPS_PRESET_30);
    info.video_profile.bitrate = 4000;
    info.video_profile.codec = CHIAKI_CODEC_H264;
    static ChiakiSession session;
    ChiakiErrorCode err = chiaki_session_init(&session, &info, &s_log);
    if (err != CHIAKI_ERR_SUCCESS) {
        fprintf(stderr, "%s\n", chiaki_error_string(err));
        return 1;
    }
    chiaki_session_set_event_cb(&session, on_event, NULL);
    chiaki_session_set_video_sample_cb(&session, on_video, NULL);
    if (chiaki_session_start(&session) != CHIAKI_ERR_SUCCESS) return 1;
    pthread_t th;
    if (pthread_create(&th, NULL, key_worker, &session) == 0) pthread_detach(th);
    int how = wait_done();
    chiaki_session_stop(&session);
    chiaki_session_join(&session);
    unlink(SOCKET_PATH);
    return how == 2 ? 0 : 1; /* the key thread ends with the process; the session is not freed under it */
}

static int do_key(const char *name, const char *how) {
    char line[64];
    struct sockaddr_un a = { .sun_family = AF_UNIX, .sun_path = SOCKET_PATH };
    if (!button_bit(name) || (how && strcmp(how, "down") != 0 && strcmp(how, "up") != 0)) {
        fprintf(stderr, "buttons:");
        for (size_t i = 0; i < BUTTON_COUNT; i++) fprintf(stderr, " %s", BUTTONS[i].name);
        fprintf(stderr, "\n");
        return 1;
    }
    int n = snprintf(line, sizeof(line), "%s%s%s", name, how ? " " : "", how ? how : "");
    int fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0 || sendto(fd, line, (size_t)n, 0, (struct sockaddr *)&a, sizeof(a)) != n) {
        fprintf(stderr, "%s\n", errno == EACCES ? "the key socket is root's: run this with sudo" : "no Remote Play picture is running");
        return 1;
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc >= 3 && argc <= 4 && strcmp(argv[1], "key") == 0) return do_key(argv[2], argc == 4 ? argv[3] : NULL);
    signal(SIGPIPE, SIG_IGN);
    chiaki_log_init(&s_log, CHIAKI_LOG_WARNING | CHIAKI_LOG_ERROR, log_line, NULL);
    if (chiaki_lib_init() != CHIAKI_ERR_SUCCESS) return 1;
    if (argc == 5 && strcmp(argv[1], "register") == 0) return do_register(argv[2], argv[3], argv[4]);
    if (argc == 3 && strcmp(argv[1], "import") == 0) return do_import(argv[2]);
    if (argc == 2 && strcmp(argv[1], "stream") == 0) return do_stream();
    fprintf(stderr, "usage: remote_play register HOST ACCOUNT_ID PIN | import HOST | stream | key NAME [down|up]\n");
    return 64;
}
