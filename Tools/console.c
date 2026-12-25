/* BuTTY's PTY companion. No shell, password storage or implicit connections. */
#include <sys/types.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <netdb.h>
#include <netinet/tcp.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <stdbool.h>
#include <ctype.h>
#ifdef __APPLE__
#include <IOKit/serial/ioss.h>
#endif

enum mode { SERIAL, TELNET, RAW };
static enum mode transport;
static volatile sig_atomic_t stopping, resized;
static int peer = -1, original_flags = -1;
static bool restore_local, restore_device;
static struct termios local_tty, device_tty;

static void stop_session(int sig) { (void)sig; stopping = 1; }
static void size_changed(int sig) { (void)sig; resized = 1; }

static void cleanup(void) {
    if (original_flags != -1) fcntl(STDOUT_FILENO, F_SETFL, original_flags);
    if (restore_local) tcsetattr(STDIN_FILENO, TCSANOW, &local_tty);
    if (restore_device && peer >= 0) tcsetattr(peer, TCSANOW, &device_tty);
    if (peer >= 0) close(peer);
}
static void fail(const char *message) {
    int e = errno;
    if (!stopping) fprintf(stderr, "\r\n[BuTTY] %s (%s)\r\n", message, strerror(e));
    exit(stopping ? 0 : 1);
}
static void invalid(const char *message) {
    fprintf(stderr, "[BuTTY] %s\r\n", message);
    exit(2);
}
static int decimal(const char *s, int min, int max) {
    if (!*s) invalid("Sayısal değer eksik.");
    int n = 0;
    for (; *s; ++s) {
        if (!isdigit((unsigned char)*s) || n > (max - (*s-'0')) / 10)
            invalid("Geçersiz sayısal değer.");
        n = n * 10 + (*s-'0');
    }
    if (n < min || n > max) invalid("Değer aralık dışında.");
    return n;
}
static void open_serial(char **args) {
    const char *path = args[0], *parity = args[3], *flow = args[5];
    int baud = decimal(args[1], 300, 921600);
    int bits = decimal(args[2], 5, 8), stop = decimal(args[4], 1, 2);
    bool safe = (!strncmp(path, "/dev/cu.", 8) && path[8]) ||
                (!strncmp(path, "/dev/tty.", 9) && path[9]);
#ifdef BUTTY_TEST_PTY
    safe |= !strncmp(path, "/dev/ttys", 9) || !strncmp(path, "/dev/pts/", 9);
#endif
    if (!safe || strchr(path + (!strncmp(path, "/dev/cu.", 8) ? 8 : 9), '/'))
        invalid("Geçerli bir seri aygıt seçin.");
    if (strcmp(parity, "none") && strcmp(parity, "even") && strcmp(parity, "odd"))
        invalid("Eşlik ayarı geçersiz.");
    if (strcmp(flow, "none") && strcmp(flow, "rtscts") && strcmp(flow, "xonxoff"))
        invalid("Akış denetimi geçersiz.");
    peer = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (peer < 0) fail("Seri bağlantı açılamadı. Kabloyu ve bağlantı noktasını kontrol edin.");
    if (tcgetattr(peer, &device_tty)) fail("Seri aygıt ayarları okunamadı.");
    if (ioctl(peer, TIOCEXCL) < 0) fail("Seri bağlantı noktası kullanımda olabilir.");
    struct termios t = device_tty;
    cfmakeraw(&t);
    t.c_cflag &= ~(CSIZE | PARENB | PARODD | CSTOPB | CRTSCTS);
    t.c_cflag |= CLOCAL | CREAD | ((tcflag_t[]){CS5, CS6, CS7, CS8})[bits-5];
#ifdef CDTR_IFLOW
    t.c_cflag &= ~(CDTR_IFLOW | CDSR_OFLOW | CCAR_OFLOW);
#endif
    t.c_iflag &= ~(IXON | IXOFF | IXANY | INPCK | ISTRIP | IGNPAR);
    if (strcmp(parity, "none")) {
        t.c_cflag |= PARENB;
        t.c_iflag |= INPCK;
        if (!strcmp(parity, "odd")) t.c_cflag |= PARODD;
    }
    if (stop == 2) t.c_cflag |= CSTOPB;
    if (!strcmp(flow, "rtscts")) t.c_cflag |= CRTSCTS;
    if (!strcmp(flow, "xonxoff")) t.c_iflag |= IXON | IXOFF;
    t.c_cc[VMIN] = 1; t.c_cc[VTIME] = 0;
    restore_device = true;
    if (cfsetspeed(&t, (speed_t)baud) || tcsetattr(peer, TCSANOW, &t)) {
#ifdef IOSSIOSPEED
        speed_t speed = (speed_t)baud;
        if (cfsetspeed(&t, B9600) || tcsetattr(peer, TCSANOW, &t) ||
            ioctl(peer, IOSSIOSPEED, &speed) < 0)
#endif
            fail("Aygıt bu hız veya seri ayarları desteklemiyor.");
    }
}
static void open_network(const char *host, const char *service) {
    decimal(service, 1, 65535);
#ifdef BUTTY_TEST_PTY
    if (!strcmp(host, "test.socketpair")) {
        peer = decimal(service, 3, 65535);
        if (fcntl(peer, F_SETFL, O_NONBLOCK) < 0) fail("socketpair");
        return;
    }
#endif
    if (!*host || strlen(host) > 1024) invalid("Sunucu adresi geçersiz.");
    struct addrinfo hints = {0}, *list = NULL;
    hints.ai_socktype = SOCK_STREAM;
    hints.ai_family = AF_UNSPEC;
    hints.ai_flags = AI_NUMERICSERV;
    int e = getaddrinfo(host, service, &hints, &list);
    if (e) {
        fprintf(stderr, "[BuTTY] Adres çözümlenemedi (%s).\r\n", gai_strerror(e));
        exit(1);
    }
    int last = ECONNREFUSED;
    for (struct addrinfo *p = list; p && !stopping; p = p->ai_next) {
        int sock = socket(p->ai_family, p->ai_socktype, p->ai_protocol);
        if (sock < 0) { last = errno; continue; }
        int flags = fcntl(sock, F_GETFL);
        if (flags < 0 || fcntl(sock, F_SETFL, flags | O_NONBLOCK) < 0) {
            last = errno; close(sock); continue;
        }
        int yes = 1;
        setsockopt(sock, IPPROTO_TCP, TCP_NODELAY, &yes, sizeof yes);
        setsockopt(sock, SOL_SOCKET, SO_KEEPALIVE, &yes, sizeof yes);
        int result = connect(sock, p->ai_addr, p->ai_addrlen);
        if (result < 0 && errno == EINPROGRESS) {
            struct pollfd f = {sock, POLLOUT, 0};
            do { result = poll(&f, 1, 10000); }
            while (result < 0 && errno == EINTR && !stopping);
            if (result > 0) {
                int err = 0; socklen_t len = sizeof err;
                result = getsockopt(sock, SOL_SOCKET, SO_ERROR, &err, &len);
                if (!result && err) { errno = err; result = -1; }
            } else if (!result) { errno = ETIMEDOUT; result = -1; }
        }
        if (!result) { peer = sock; break; }
        last = errno; close(sock);
    }
    freeaddrinfo(list);
    if (peer < 0) { errno = last; fail("Bağlantı kurulamadı."); }
}

/* Backpressure in both directions. Reads are gated for worst-case expansion:
   a 3-byte DO NAWS may elicit up to 16 bytes after IAC escaping. */
#define CHUNK 2048
struct buffer { unsigned char bytes[65536]; size_t start, end; };
static struct buffer out, wire;
static size_t space(struct buffer *b) {
    if (b->start && b->end + 10*CHUNK > sizeof b->bytes) {
        memmove(b->bytes,b->bytes + b->start,b->end - b->start);
        b->end -= b->start; b->start = 0;
    }
    return sizeof b->bytes - b->end;
}
static void put(struct buffer *b, unsigned char ch) {
    if (b->end >= sizeof b->bytes) invalid("Tampon sınırı aşıldı.");
    b->bytes[b->end++] = ch;
}
static void status(const char *message) { while (*message) put(&out, (unsigned char)*message++); }
static bool pending(struct buffer *b) { return b->end != b->start; }
static int flush_to(struct buffer *b, int dest) {
    if (!pending(b)) return 0;
    ssize_t n = write(dest, b->bytes + b->start, b->end - b->start);
    if (n > 0) {
        b->start += n;
        if (b->start == b->end) b->start = b->end = 0;
    } else if (n < 0 && errno != EAGAIN && errno != EINTR) return errno;
    return 0;
}

enum { TN_SE=240, TN_BREAK=243, TN_SB=250, TN_WILL=251, TN_WONT=252, TN_DO=253, TN_DONT=254, TN_IAC=255 };
enum { TN_BINARY=0, TN_ECHO=1, TN_SGA=3, TN_TTYPE=24, TN_NAWS=31 };
static bool local_opts[256], remote_opts[256];
static void encoded(unsigned char c) {
    put(&wire,c);
    if (c == TN_IAC) put(&wire,c);
}
static void send_size(void) {
    struct winsize ws = {0};
    if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) < 0 || !ws.ws_col || !ws.ws_row) {
        ws.ws_col = 80; ws.ws_row = 24;
    }
    put(&wire,TN_IAC); put(&wire,TN_SB); put(&wire,TN_NAWS);
    encoded(ws.ws_col >> 8); encoded(ws.ws_col & 255);
    encoded(ws.ws_row >> 8); encoded(ws.ws_row & 255);
    put(&wire,TN_IAC); put(&wire,TN_SE);
}
static void negotiate(unsigned char op, unsigned char opt) {
    bool local = op == TN_DO || op == TN_DONT;
    bool on = op == TN_DO || op == TN_WILL;
    bool supported = opt == TN_BINARY || opt == TN_SGA ||
                    (local ? (opt == TN_TTYPE || opt == TN_NAWS) : opt == TN_ECHO);
    bool *state = local ? local_opts : remote_opts;
    if (state[opt] == on) return;
    state[opt] = on && supported;
    put(&wire,TN_IAC);
    put(&wire,local ? (state[opt] ? TN_WILL : TN_WONT) : (state[opt] ? TN_DO : TN_DONT));
    put(&wire,opt);
    if (local && opt == TN_NAWS && state[opt]) send_size();
}
static void receive_telnet(unsigned char c) {
    static enum { DATA, COMMAND, OPT, SUB, SUBESC } state;
    static unsigned char op, sb[2];
    static int used;
    static bool after_cr;
    switch (state) {
    case DATA:
        if (c == TN_IAC) { state = COMMAND; break; }
        if (after_cr && c == 0 && !remote_opts[TN_BINARY]) { after_cr = false; break; }
        after_cr = c == '\r';
        put(&out,c); break;
    case COMMAND:
        state = DATA;
        if (c == TN_IAC) { put(&out,c); after_cr = false; }
        else if (c >= TN_WILL && c <= TN_DONT) { op = c; state = OPT; }
        else if (c == TN_SB) { used = 0; state = SUB; }
        break;
    case OPT: negotiate(op,c); state = DATA; break;
    case SUB:
        if (c == TN_IAC) state = SUBESC;
        else if (used < 2) sb[used++] = c;
        else used = 3;
        break;
    case SUBESC:
        if (c != TN_SE) { used = 3; state = SUB; break; }
        if (used == 2 && sb[0] == TN_TTYPE && sb[1] == 1 && local_opts[TN_TTYPE]) {
            const unsigned char answer[] = {TN_IAC,TN_SB,TN_TTYPE,0,'x','t','e','r','m',TN_IAC,TN_SE};
            for (size_t i = 0; i < sizeof answer; i++) put(&wire,answer[i]);
        }
        state = DATA; break;
    }
}
static void keyboard(unsigned char c, bool *showed_help) {
    static bool escape, previous_cr;
    if (escape) {
        escape = false;
        if (c == 'q' || c == 'Q' || c == '.') { stopping = 1; return; }
        if (c == 'b' || c == 'B') {
            if (transport == SERIAL) {
                if (tcsendbreak(peer,0) < 0 && !*showed_help) {
                    status("\r\n[BuTTY] Break gönderilemedi.\r\n"); *showed_help = true;
                }
            } else if (transport == TELNET) { put(&wire,TN_IAC); put(&wire,TN_BREAK); }
            else if (!*showed_help) { status("\r\n[BuTTY] Ham TCP ile Break gönderilemez.\r\n"); *showed_help = true; }
            return;
        }
        if (c != 0x1d) {
            if (!*showed_help) status("\r\n[BuTTY] Ctrl+] q: çıkış   b: Break   Ctrl+]: gerçek Ctrl+]\r\n");
            *showed_help = true;
            return;
        }
    } else if (c == 0x1d) { escape = true; return; }
    if (transport != TELNET) { put(&wire,c); return; }
    if (!local_opts[TN_BINARY]) {
        if (c == '\r') { encoded('\r'); encoded('\n'); previous_cr = true; return; }
        if (previous_cr && c == '\n') { previous_cr = false; return; }
    }
    previous_cr = false;
    encoded(c);
}
/* End-of-file on a serial device means it went away. TCP FIN is a normal
   close unless the socket has a pending error. Read data before SO_ERROR,
   since retrieving SO_ERROR consumes the error on some platforms. */
static int peer_end(short events) {
    if (transport == SERIAL) return ENXIO;
    int error = 0;
    socklen_t len = sizeof error;
    if (getsockopt(peer, SOL_SOCKET, SO_ERROR, &error, &len) < 0) return errno;
    if (!error && (events & POLLERR)) return EIO;
    return error;
}
static void receive_chunk(const unsigned char *data, ssize_t n) {
    for (ssize_t i = 0; i < n; ++i) {
        if (transport == TELNET) receive_telnet(data[i]); else put(&out, data[i]);
    }
}
static int relay(void) {
    unsigned char data[CHUNK];
    bool eof = false;
    int error = 0, remaining = 0;
    while (!stopping && (!eof || pending(&out))) {
        if (!eof && !error && resized && space(&wire) >= 16) {
            resized = 0;
            if (transport == TELNET && local_opts[TN_NAWS]) send_size();
        }
        bool room = !eof && space(&out) >= 2*CHUNK;
        if (error && room) {
            // A failed send can coexist with unread response data. Read only
            // the queued bytes, without waiting for FIN or sending Telnet replies.
            wire.start = wire.end = 0;
            ssize_t n = read(peer, data, remaining < CHUNK ? remaining : CHUNK);
            if (n < 0 && errno == EINTR) continue;
            if (n > 0) {
                receive_chunk(data, n);
                remaining -= (int)n;
            }
            if (n <= 0 || !remaining) eof = true;
            continue;
        }
        bool can_read = room && space(&wire) >= 10*CHUNK;
        struct pollfd f[] = {
            {can_read ? STDIN_FILENO : -1, POLLIN, 0},
            {pending(&out) ? STDOUT_FILENO : -1, POLLOUT, 0},
            {room ? peer : -1,
                (short)((can_read ? POLLIN : 0) | (pending(&wire) ? POLLOUT : 0)), 0}
        };
        int r = poll(f, 3, 1000);
        if (r < 0) { if (errno == EINTR) continue; fail("Bağlantı izlenemedi."); }
        if (f[1].revents & (POLLHUP|POLLERR|POLLNVAL)) break;
        if ((f[1].revents & POLLOUT) && flush_to(&out, STDOUT_FILENO))
            fail("Terminale yazılamadı.");
        if (f[2].revents & POLLNVAL) { error = EBADF; eof = true; continue; }
        if (f[2].revents & (POLLIN|POLLHUP|POLLERR)) {
            // HUP/ERR can arrive while the outbound queue is full. Drain any
            // remaining input before reporting the disconnect to the PTY.
            if (!can_read) wire.start = wire.end = 0;
            ssize_t n = read(peer, data, CHUNK);
            if (n < 0 && errno == EINTR) continue;
            if (n < 0 && errno == EAGAIN && !(f[2].revents & (POLLHUP|POLLERR))) continue;
            if (n <= 0) {
                error = n < 0 && errno != EAGAIN ? errno : peer_end(f[2].revents);
                eof = true;
                continue;
            }
            receive_chunk(data, n);
        }
        if (f[2].revents & POLLOUT) {
            error = flush_to(&wire, peer);
            if (error) {
                if (transport == SERIAL || ioctl(peer, FIONREAD, &remaining) < 0 || remaining <= 0)
                    eof = true;
                continue;
            }
        }
        if (f[0].revents & (POLLHUP|POLLERR|POLLNVAL)) break;
        if (f[0].revents & POLLIN) {
            ssize_t n = read(STDIN_FILENO, data, CHUNK);
            if (!n || (n < 0 && (errno == EIO || errno == ECONNRESET))) break;
            if (n < 0 && errno != EAGAIN && errno != EINTR) fail("Terminal okunamadı.");
            bool showed_help = false;
            for (ssize_t i=0; i<n && !stopping; ++i) keyboard(data[i], &showed_help);
        }
    }
    return error;
}
int main(int argc, char **argv) {
    if (argc == 8 && !strcmp(argv[1], "serial")) transport = SERIAL;
    else if (argc == 4 && !strcmp(argv[1], "telnet")) transport = TELNET;
    else if (argc == 4 && !strcmp(argv[1], "raw")) transport = RAW;
    else invalid("Bağlantı türü veya parametreleri geçersiz.");
    struct sigaction action = {0};
    sigemptyset(&action.sa_mask);
    action.sa_handler = stop_session;
    sigaction(SIGTERM, &action, NULL); sigaction(SIGHUP, &action, NULL);
    sigaction(SIGINT, &action, NULL); sigaction(SIGQUIT, &action, NULL);
    action.sa_handler = size_changed; sigaction(SIGWINCH, &action, NULL);
    signal(SIGPIPE,SIG_IGN);
    atexit(cleanup);
    if (tcgetattr(STDIN_FILENO, &local_tty) < 0) fail("Terminal açılamadı.");
    struct termios raw = local_tty;
    cfmakeraw(&raw);
    raw.c_cc[VMIN] = 1; raw.c_cc[VTIME] = 0;
    restore_local = true;
    if (tcsetattr(STDIN_FILENO,TCSANOW,&raw)) fail("Terminal ayarlanamadı.");
    if (transport == SERIAL) open_serial(argv+2); else open_network(argv[2],argv[3]);
    if (stopping) return 0;
    original_flags = fcntl(STDOUT_FILENO, F_GETFL);
    if (original_flags < 0 || fcntl(STDOUT_FILENO, F_SETFL, original_flags | O_NONBLOCK) < 0)
        fail("Terminal çıkışı ayarlanamadı.");
    int error = relay();
    // The terminal descriptors may share O_NONBLOCK. Restore blocking output
    // before printing the final diagnostic after a large response.
    fcntl(STDOUT_FILENO, F_SETFL, original_flags);
    if (error) {
        errno = error;
        if (transport == SERIAL) fail("Seri bağlantı kesildi. Kabloyu ve seri portu kontrol edin.");
        if (error == ECONNRESET) fail("Bağlantı uzak uç tarafından sıfırlandı.");
        fail("Ağ bağlantısı kesildi.");
    }
    if (!stopping) fprintf(stderr,"\r\n[BuTTY] Bağlantı kapandı.\r\n");
    return 0;
}
