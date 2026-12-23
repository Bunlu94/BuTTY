#!/usr/bin/env python3
"""BuTTY's production helpers over real loopback TCP and a fresh local PTY.

Usage: python3 Tests/loopback.py /path/to/butty-console [path/to/plink]
The optional Plink test uses the console's sibling plink by default. It stops
at the SSH version lines; no key exchange or login is attempted by the peer.
"""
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
import sys
import tempfile
import termios
import time

HOST = "127.0.0.1"
TIMEOUT = 6


def check(ok, message):
    if not ok:
        raise AssertionError(message)


def receive(fd, expected, label):
    """Read precisely one frame, independent of stream fragmentation."""
    deadline = time.monotonic() + TIMEOUT
    data = bytearray()
    while len(data) < len(expected):
        left = deadline - time.monotonic()
        if left <= 0 or not select.select([fd], [], [], left)[0]:
            raise TimeoutError(f"{label}: received only {len(data)} of {len(expected)} bytes")
        chunk = os.read(fd, len(expected) - len(data))
        if not chunk:
            raise EOFError(f"{label}: closed after {len(data)} bytes")
        data.extend(chunk)
    check(data == expected, f"{label}: got {bytes(data[:60])!r}, expected {expected[:60]!r}")


@contextlib.contextmanager
def listener():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as server:
        server.settimeout(TIMEOUT)
        server.bind((HOST, 0))
        server.listen(1)
        yield server, str(server.getsockname()[1])


@contextlib.contextmanager
def child(args, **kwargs):
    proc = subprocess.Popen(args, close_fds=True, **kwargs)
    try:
        yield proc
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=2)


def resize(fd, columns, lines):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", lines, columns, 0, 0))


def tty_mode(fd):
    state = termios.tcgetattr(fd)
    # Darwin marks input for reprocessing on return to canonical mode.
    state[3] &= ~getattr(termios, "PENDIN", 0)
    return state


def console_test(exe, mode):
    with listener() as (server, port):
        master, slave = pty.openpty()
        try:
            original = tty_mode(slave)
            resize(slave, 100, 32)
            with child([str(exe), mode, HOST, port], stdin=slave, stdout=slave, stderr=slave) as proc:
                conn, addr = server.accept()
                with conn:
                    check(addr[0] == HOST, "unexpected peer")
                    conn.settimeout(TIMEOUT)
                    peer = conn.fileno()
                    if mode == "raw":
                        # Byte-for-byte delivery including bytes with special meaning to Telnet.
                        packet = bytes(range(256)) * 32
                        conn.sendall(packet)
                        receive(master, packet, "raw receive")
                        sent = b"rx\x00\xff\x03\x04\r\n"
                        os.write(master, sent)
                        receive(peer, sent, "raw send")
                        conn.shutdown(socket.SHUT_WR)
                    else:
                        conn.sendall(b"\xff\xfb\x01\xff\xfd\x1f")
                        receive(peer, b"\xff\xfd\x01\xff\xfb\x1f\xff\xfa\x1f\x00d\x00 \xff\xf0",
                                "Telnet remote echo and initial size")
                        resize(slave, 255, 40)
                        proc.send_signal(signal.SIGWINCH)
                        receive(peer, b"\xff\xfa\x1f\x00\xff\xff\x00(\xff\xf0", "Telnet resize with IAC")
                        conn.sendall(b"switch\xff\xff\r\x00# ")
                        receive(master, b"switch\xff\r# ", "Telnet receive")
                        os.write(master, b"hello\r\xff")
                        receive(peer, b"hello\r\n\xff\xff", "Telnet send")
                        os.write(master, b"\x1dq")
                    check(proc.wait(timeout=TIMEOUT) == 0, f"{mode}: nonzero exit")
                    check(conn.recv(1) == b"", f"{mode}: client did not close cleanly")
                check(tty_mode(slave) == original, f"{mode}: local terminal not restored")
        finally:
            os.close(master)
            os.close(slave)
    print(f"PASS {mode} TCP over loopback, PTY and clean shutdown", flush=True)


def plink_test(exe):
    with tempfile.TemporaryDirectory(prefix="butty-plink-") as home, listener() as (server, port):
        env = {"HOME": home, "PUTTYDIR": home, "XDG_CONFIG_HOME": home, "TMPDIR": home,
               "PATH": "/usr/bin:/bin", "LC_ALL": "C"}
        args = [str(exe), "-batch", "-noagent", "-ssh", "-P", port, HOST]
        with child(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, env=env) as proc:
            conn, addr = server.accept()
            with conn:
                check(addr[0] == HOST, "unexpected peer")
                conn.settimeout(TIMEOUT)
                conn.sendall(b"SSH-2.0-BuTTY_local_test\r\n")
                # Read only the client identification line; the peer never sends binary packets.
                banner = bytearray()
                deadline = time.monotonic() + TIMEOUT
                while len(banner) < 255 and not banner.endswith(b"\n"):
                    conn.settimeout(max(0.01, deadline - time.monotonic()))
                    c = conn.recv(1)
                    if not c:
                        break
                    banner += c
                check(banner.startswith(b"SSH-2.0-") and banner.endswith(b"\n"),
                      "missing Plink SSH identification line")
            check(proc.wait(timeout=TIMEOUT) > 0, "Plink should report the deliberate early close")
    print("PASS Plink SSH version exchange only, intentional disconnect before authentication", flush=True)


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    helper = Path(sys.argv[1]).resolve(strict=True)
    plink = Path(sys.argv[2]).resolve(strict=True) if len(sys.argv) == 3 else helper.with_name("plink")
    for protocol in ("raw", "telnet"):
        console_test(helper, protocol)
    if plink.is_file():
        plink_test(plink)
    else:
        print("SKIP Plink: no sibling executable (supply the second argument to require it)")
