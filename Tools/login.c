/* Local username prompt. The selected client owns authentication. */
#define _DARWIN_C_SOURCE 1
#include <errno.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <termios.h>
#include <unistd.h>

enum { USER_LIMIT = 255 };
static volatile sig_atomic_t interrupted;

static void stop(int sig) {
    interrupted = sig;
}

/* Neither argv[0] nor PATH identifies our bundle. Resolve the running image. */
static bool sibling_tool(char path[PATH_MAX], const char *tool) {
    char image[PATH_MAX];
    uint32_t size = sizeof image;
    if (_NSGetExecutablePath(image, &size) != 0 || !realpath(image, path))
        return false;
    char *slash = strrchr(path, '/');
    if (!slash || (size_t)(slash - path) + 1 + strlen(tool) + 1 > PATH_MAX)
        return false;
    strcpy(slash + 1, tool);
    struct stat st;
    return lstat(path, &st) == 0 && S_ISREG(st.st_mode) && access(path, X_OK) == 0;
}

static bool username_byte(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
           (c >= '0' && c <= '9') || c == '_' || c == '.' || c == '+' || c == '-';
}

/* Read exactly one line. Echo only safe bytes; never pass queued paste data
 * on to a password prompt, or let the kernel silently truncate a long name. */
static int read_name(char name[USER_LIMIT + 1]) {
    size_t used = 0;
    fputs("login as: ", stdout);
    if (fflush(stdout) == EOF) return 1;
    while (!interrupted) {
        unsigned char input[512];
        ssize_t n = read(STDIN_FILENO, input, sizeof input);
        if (n <= 0) return 1;
        for (ssize_t i = 0; i < n; ++i) {
            unsigned char c = input[i];
            if (c == 3 || c == 4 || interrupted) return 1;  /* Ctrl+C, Ctrl+D */
            if (c == '\r' || c == '\n') {
                if (c == '\r' && i+1 < n && input[i+1] == '\n') ++i;
                if (!used || i+1 != n) return 2;
                /* A multi-line paste can arrive across multiple PTY reads. */
                struct pollfd tty = { .fd = STDIN_FILENO, .events = POLLIN };
                int pending = poll(&tty, 1, 100);
                if (pending < 0 || interrupted) return 1;
                if (pending > 0) return 2;
                name[used] = '\0';
                return 0;
            }
            if (c == '\b' || c == 127) {
                if (used) {
                    --used;
                    fputs("\b \b", stdout);
                }
            } else {
                if (used == USER_LIMIT || !username_byte(c) || (!used && c == '-'))
                    return 2;
                name[used++] = (char)c;
                putchar(c);
            }
        }
        if (fflush(stdout) == EOF) return 1;
    }
    return 1;
}

static int prompt(char name[USER_LIMIT + 1]) {
    struct termios saved;
    if (!isatty(STDOUT_FILENO) || tcgetattr(STDIN_FILENO, &saved) != 0)
        return 1;
    struct sigaction action = {0};
    action.sa_handler = stop;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGHUP, &action, NULL) || sigaction(SIGINT, &action, NULL) ||
        sigaction(SIGTERM, &action, NULL)) return 1;
    struct termios mode = saved;
    cfmakeraw(&mode);
    mode.c_cc[VMIN] = 1;
    mode.c_cc[VTIME] = 0;
    if (tcsetattr(STDIN_FILENO, TCSANOW, &mode) != 0) return 1;
    int result = read_name(name);
    fputs("\r\n", stdout);
    fflush(stdout);
    int restored;
    do {
        restored = tcsetattr(STDIN_FILENO, TCSAFLUSH, &saved);
    } while (restored < 0 && errno == EINTR);
    return restored < 0 || interrupted ? 1 : result;
}

int main(int argc, char **argv) {
    char sibling[PATH_MAX], name[USER_LIMIT + 1];
    char *path;
    bool user_option = false;
    if (argc < 3) return 2;
    const char *client = argv[1];
    if (!strcmp(client, "plink") || !strcmp(client, "psftp") || !strcmp(client, "pscp")) {
        if (!sibling_tool(sibling, client)) {
            fprintf(stderr, "[BuTTY] Bundled %s is unavailable.\n",
                    !strcmp(client, "plink") ? "Plink" : client);
            return 1;
        }
        path = sibling;
    } else if (!strcmp(client, "openssh")) {
        path = "/usr/bin/ssh";
    } else if (!strcmp(client, "sftp") || !strcmp(client, "scp")) {
        path = !strcmp(client, "sftp") ? "/usr/bin/sftp" : "/usr/bin/scp";
        user_option = true;  /* -l is a bandwidth limit for these two clients. */
    } else return 2;

    int result = prompt(name);
    if (result) {
        if (result == 2)
            fputs("[BuTTY] Enter one username (1-255 letters, digits, _ . + -), "
                  "without a leading hyphen.\n", stderr);
        return result;
    }
    char **args = calloc((size_t)argc + 2, sizeof(*args));
    if (!args || interrupted) return 1;
    args[0] = path;
    char option[sizeof "User=" + USER_LIMIT];
    if (user_option) {
        snprintf(option, sizeof option, "User=%s", name);
        args[1] = "-o";
        args[2] = option;
    } else {
        args[1] = "-l";
        args[2] = name;
    }
    memcpy(args+3, argv+2, (size_t)(argc-2) * sizeof(*args));
    execv(path, args);
    perror("[BuTTY] Could not start client");
    return 1;
}
