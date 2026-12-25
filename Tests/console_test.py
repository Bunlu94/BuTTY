#!/usr/bin/env python3
"""Integration checks using only ephemeral local PTYs and localhost sockets."""
import contextlib
import fcntl
import os
from pathlib import Path
import pty
import select
import signal
import socket
import struct
import subprocess
import tempfile
import termios
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
ESC = b"\x1d"


def read_until(fd, expected, timeout=4):
    end = time.monotonic() + timeout
    seen = b""
    while expected not in seen:
        wait = end - time.monotonic()
        if wait <= 0 or not select.select([fd], [], [], wait)[0]:
            raise AssertionError(f"Expected {expected[:60]!r}, got {seen[:80]!r}")
        block = os.read(fd if isinstance(fd, int) else fd.fileno(), 32768)
        if not block:
            raise AssertionError(f"EOF before {expected[:60]!r}")
        seen += block
    return seen


def tty_config(fd):
    # On Darwin the kernel sets PENDIN while ICANON is being restored.
    attrs = termios.tcgetattr(fd)
    attrs[3] &= ~getattr(termios, "PENDIN", 0)
    return attrs


def winsize(fd, width, height):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", height, width, 0, 0))


@contextlib.contextmanager
def terminal():
    m, s = pty.openpty()
    try:
        yield m, s
    finally:
        os.close(m)
        os.close(s)


class ConsoleTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory(prefix="butty-console-")
        cls.bin = Path(cls.work.name) / "test-console"
        cls.prod = Path(cls.work.name) / "butty-console"
        for path, opts in [(cls.bin, ["-DBUTTY_TEST_PTY"]), (cls.prod, [])]:
            subprocess.run(["/usr/bin/clang", "-Wall", "-Wextra", "-Werror", "-O2",
                            *opts, str(ROOT / "Tools/console.c"), "-o", str(path)], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.work.cleanup()

    @contextlib.contextmanager
    def session(self, *args, test_device=False, pass_fds=(), executable=None):
        with terminal() as (m, s):
            initial = tty_config(s)
            winsize(s, 112, 36)
            exe = executable or (self.bin if test_device else self.prod)
            proc = subprocess.Popen([str(exe), *args],
                                    stdin=s, stdout=s, stderr=s, close_fds=True, pass_fds=pass_fds)
            try:
                yield m, proc
            finally:
                if proc.poll() is None:
                    proc.terminate()
                    try:
                        proc.wait(timeout=3)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait()
                self.assertEqual(initial, tty_config(s), "local TTY not restored")

    @contextlib.contextmanager
    def local(self, mode):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as srv:
            srv.settimeout(4)
            try:
                srv.bind(("127.0.0.1", 0))
            except PermissionError:
                # No listening socket needed when local TCP binds are restricted.
                client, other = socket.socketpair()
                with client, other:
                    with self.session(mode, "test.socketpair", str(client.fileno()),
                                      test_device=True, pass_fds=(client.fileno(),)) as (ui, proc):
                        client.close()
                        yield ui, proc, other
                return
            srv.listen(1)
            with self.session(mode, "127.0.0.1", str(srv.getsockname()[1])) as (ui, proc):
                conn, _ = srv.accept()
                with conn:
                    conn.settimeout(4)
                    yield ui, proc, conn

    def wait_for_serial(self, serial, proc):
        deadline = time.monotonic() + 3
        while termios.tcgetattr(serial)[3] & termios.ICANON:
            if proc.poll() is not None or time.monotonic() >= deadline:
                self.fail("serial setup failed")
            time.sleep(.01)

    def test_serial_8n1_roundtrip_and_escape(self):
        with terminal() as (device, serial):
            original = tty_config(serial)
            with self.session("serial", os.ttyname(serial), "9600", "8", "none", "1", "none",
                              test_device=True) as (ui, proc):
                self.wait_for_serial(serial, proc)
                settings = termios.tcgetattr(serial)
                self.assertEqual(settings[4:6], [termios.B9600]*2)
                self.assertEqual(settings[2] & termios.CSIZE, termios.CS8)
                self.assertFalse(settings[0] & (termios.IXON | termios.IXOFF))
                self.assertFalse(settings[2] & (termios.PARENB | termios.CSTOPB))
                os.write(device, b"console# ")
                read_until(ui, b"console# ")
                os.write(ui, b"hello\r\x03" + ESC + ESC)
                self.assertEqual(read_until(device, b"hello\r\x03" + ESC), b"hello\r\x03" + ESC)
                os.write(ui, ESC+b"?")
                read_until(ui, b"Ctrl+]")
                os.write(ui, ESC+b"q")
                self.assertEqual(proc.wait(timeout=3), 0)
            self.assertEqual(original, tty_config(serial))

    def test_serial_disconnect_is_not_clean_exit(self):
        device, serial = pty.openpty()
        try:
            with self.session("serial", os.ttyname(serial), "115200", "8", "none", "1", "none",
                              test_device=True) as (ui, proc):
                self.wait_for_serial(serial, proc)
                os.write(device, b"last console line")
                read_until(ui, b"last console line")
                os.close(device)
                device = None
                read_until(ui, "Seri bağlantı kesildi".encode())
                self.assertEqual(proc.wait(timeout=3), 1)
        finally:
            if device is not None:
                os.close(device)
            os.close(serial)

    def test_reset_drains_last_output_before_failure(self):
        # A UNIX socketpair cannot generate a TCP RST. Inject ECONNRESET only
        # after all payload bytes in this test executable. loopback.py also
        # exercises the shipping binary against a real TCP reset.
        header = Path(self.work.name) / "reset.h"
        header.write_text("""
#include <errno.h>
#include <unistd.h>
static ssize_t reset_read(int fd, void *buffer, size_t count) {
    ssize_t result = read(fd, buffer, count);
    if (fd > STDERR_FILENO && result == 0) { errno = ECONNRESET; return -1; }
    return result;
}
#define read reset_read
""")
        exe = Path(self.work.name) / "reset-console"
        subprocess.run(["/usr/bin/clang", "-Wall", "-Wextra", "-Werror", "-O2", "-DBUTTY_TEST_PTY",
                        "-include", str(header), str(ROOT / "Tools/console.c"), "-o", str(exe)], check=True)
        for mode in ("raw", "telnet"):
            local, remote = socket.socketpair()
            with self.subTest(mode=mode), local, remote:
                with self.session(mode, "test.socketpair", str(local.fileno()), executable=exe,
                                  pass_fds=(local.fileno(),)) as (ui, proc):
                    local.close()
                    payload = b"data" * 10240 + b"last line"
                    remote.settimeout(4)
                    remote.sendall(payload)
                    remote.shutdown(socket.SHUT_WR)
                    seen = read_until(ui, "uzak uç tarafından sıfırlandı".encode())
                    self.assertTrue(seen.startswith(payload + b"\r\n[BuTTY]"))
                    self.assertEqual(proc.wait(timeout=3), 1)

    def test_write_error_drains_queued_response_without_waiting_for_fin(self):
        # Pause a peer write until the test has queued the entire response.
        # A second keystroke releases the write with an injected reset.
        header = Path(self.work.name) / "write-reset.h"
        header.write_text("""
#include <errno.h>
#include <poll.h>
#include <unistd.h>
static ssize_t reset_write(int fd, const void *buffer, size_t count) {
    if (fd <= STDERR_FILENO) return write(fd, buffer, count);
    if (write(fd, buffer, count) < 0) return -1;
    struct pollfd gate = {STDIN_FILENO, POLLIN, 0};
    errno = poll(&gate, 1, 3000) == 1 ? ECONNRESET : ETIMEDOUT;
    return -1;
}
#define write reset_write
""")
        exe = Path(self.work.name) / "write-reset-console"
        subprocess.run(["/usr/bin/clang", "-Wall", "-Wextra", "-Werror", "-O2", "-DBUTTY_TEST_PTY",
                        "-include", str(header), str(ROOT / "Tools/console.c"), "-o", str(exe)], check=True)
        for mode in ("raw", "telnet"):
            local, remote = socket.socketpair()
            with self.subTest(mode=mode), local, remote:
                with self.session(mode, "test.socketpair", str(local.fileno()), executable=exe,
                                  pass_fds=(local.fileno(),)) as (ui, proc):
                    local.close()
                    remote.settimeout(3)
                    remote.sendall(b"ready")
                    read_until(ui, b"ready")
                    os.write(ui, b"k")
                    self.assertEqual(remote.recv(1), b"k")
                    payload = b"data" * 1536 + b"last line"
                    remote.sendall(payload)
                    os.write(ui, b"x")
                    seen = read_until(ui, "uzak uç tarafından sıfırlandı".encode())
                    self.assertTrue(seen.startswith(payload + b"\r\n[BuTTY]"), f"received {len(seen)} bytes")
                    self.assertEqual(proc.wait(timeout=3), 1)

    def test_validations(self):
        for args in [
            ("serial", "/tmp/fake", "9600", "8", "none", "1", "none"),
            ("serial", "/dev/cu.foo", "9600", "8", "mark", "1", "none"),
            ("serial", "/dev/cu.foo", "0", "8", "none", "1", "none"),
            ("serial", "/dev/cu.foo", "9600", "8", "none", "2", "invalid"),
            ("raw", "127.0.0.1", "65536"),
            ("telnet", "127.0.0.1", "23a"),
        ]:
            with self.subTest(args=args), self.session(*args) as (ui, proc):
                self.assertEqual(proc.wait(timeout=3), 2)
                read_until(ui, b"[BuTTY]")

    def test_raw_binary_and_remote_close(self):
        with self.local("raw") as (ui, proc, sock):
            data = bytes(range(256))*200
            sock.sendall(data)
            self.assertEqual(read_until(ui, data), data)
            payload = b"k\x00\xff\x03\x04\r\n"
            os.write(ui, payload)
            self.assertEqual(read_until(sock, payload), payload)
            sock.shutdown(socket.SHUT_WR)
            self.assertEqual(proc.wait(timeout=4), 0)

    def test_telnet_negotiation_escapes_and_resize(self):
        with self.local("telnet") as (ui, proc, sock):
            def exchange(given, expected):
                sock.sendall(given)
                self.assertEqual(read_until(sock, expected), expected)
            sock.sendall(b"\xff")
            exchange(b"\xfb\x01", b"\xff\xfd\x01")
            exchange(b"\xff\xfd\x1f", b"\xff\xfb\x1f\xff\xfa\x1f\x00p\x00$\xff\xf0")
            winsize(ui, 255, 50)
            proc.send_signal(signal.SIGWINCH)
            read_until(sock, b"\xff\xfa\x1f\x00\xff\xff\x002\xff\xf0")
            exchange(b"\xff\xfd\x18", b"\xff\xfb\x18")
            exchange(b"\xff\xfa\x18\x01\xff\xf0", b"\xff\xfa\x18\x00xterm\xff\xf0")
            exchange(b"\xff\xfd\x27", b"\xff\xfc\x27")
            sock.sendall(b"ok\xff\xff\r\x00# ")
            self.assertEqual(read_until(ui, b"ok\xff\r# "), b"ok\xff\r# ")
            os.write(ui, b"hi\r" + ESC + b"b" + b"\xff")
            read_until(sock, b"hi\r\n\xff\xf3\xff\xff")
            proc.terminate()
            self.assertEqual(proc.wait(timeout=3), 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
