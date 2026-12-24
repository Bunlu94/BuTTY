#!/usr/bin/env python3
"""BuTTY's production helpers over real loopback TCP and a fresh local PTY.

Usage: python3 Tests/loopback.py /path/to/butty-console [path/to/plink]
SSH client tests use fresh temporary home directories and stop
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


def console_test(exe, mode, reset=False):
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
                    if reset:
                        conn.sendall(b"last line")
                        receive(master, b"last line", mode + " output before RST")
                        conn.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
                        conn.close()
                        check(proc.wait(timeout=TIMEOUT) == 1, f"{mode}: TCP reset counted as clean exit")
                    elif mode == "raw":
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
                    if not reset:
                        check(proc.wait(timeout=TIMEOUT) == 0, f"{mode}: nonzero exit")
                        check(conn.recv(1) == b"", f"{mode}: client did not close cleanly")
                check(tty_mode(slave) == original, f"{mode}: local terminal not restored")
        finally:
            os.close(master)
            os.close(slave)
    outcome = "reset detected" if reset else "clean shutdown"
    print(f"PASS {mode} TCP over loopback, PTY and {outcome}", flush=True)


def client_banner(conn, mode):
    """Read only the identification line. The peer never sends binary packets."""
    banner = bytearray()
    deadline = time.monotonic() + TIMEOUT
    while len(banner) < 255 and not banner.endswith(b"\n"):
        conn.settimeout(max(0.01, deadline - time.monotonic()))
        c = conn.recv(1)
        if not c:
            break
        banner += c
    check(banner.startswith(b"SSH-2.0-") and banner.endswith(b"\n"),
          mode+": missing SSH identification line")
    return banner


def parallel_login_test(exe):
    with contextlib.ExitStack() as stack:
        sessions = []
        for i, backend in enumerate(("plink", "openssh", "plink")):
            server, port = stack.enter_context(listener())
            home = stack.enter_context(tempfile.TemporaryDirectory(prefix="butty-pty-"))
            env = {"HOME": home, "PUTTYDIR": home, "XDG_CONFIG_HOME": home, "TMPDIR": home,
                   "PATH": "/usr/bin:/bin", "LC_ALL": "C"}
            master, slave = pty.openpty()
            stack.callback(os.close, master)
            stack.callback(os.close, slave)
            if backend == "plink":
                args = ["-ssh", "-2", "-t", "-P", port, "-a", "-noagent", "-batch", HOST]
            else:
                args = ["-F", "/dev/null", "-p", port, "-t", "-o", "IdentityAgent=none",
                        "-o", "IdentityFile=none", "-o", "BatchMode=yes", "--", HOST]
            proc = stack.enter_context(child([str(exe), backend, *args], env=env, cwd=home,
                                             stdin=slave, stdout=slave, stderr=slave))
            sessions.append((server, master, proc, backend, f"fixture{i}".encode()))

        for _, master, _, backend, _ in sessions:
            receive(master, b"login as: ", backend + " prompt")
        check(not select.select([s[0] for s in sessions], [], [], 0.2)[0],
              "SSH connected before username submission")
        for _, master, _, _, user in sessions:
            os.write(master, user + b"\r")
        for _, master, _, backend, user in sessions:
            receive(master, user + b"\r\n", backend + " username echo")

        peers = []
        for server, master, proc, backend, _ in sessions:
            conn, addr = server.accept()
            stack.enter_context(conn)
            check(addr[0] == HOST, "unexpected peer")
            expected = b"PuTTY" if backend == "plink" else b"OpenSSH"
            check(expected in client_banner(conn, backend), "wrong SSH backend")
            peers.append((conn, proc, master))
        # No server banner: all clients must still be waiting for identification.
        while peers:
            check(all(p.poll() is None for _, p, _ in peers), "another SSH tab exited early")
            conn, proc, master = peers.pop()
            conn.close()
            # Plink can wait for its last diagnostic to drain before restoring
            # the terminal. Consume PTY output as SwiftTerm does in a real tab.
            deadline = time.monotonic() + TIMEOUT
            while proc.poll() is None and time.monotonic() < deadline:
                if select.select([master], [], [], 0.05)[0]:
                    os.read(master, 4096)
            check(proc.wait(timeout=0.5) > 0, "expected disconnect before authentication")
    print("PASS three simultaneous SSH PTYs, independent prompts, banners and disconnects", flush=True)


def ssh_test(exe, mode):
    with tempfile.TemporaryDirectory(prefix="butty-plink-") as home, listener() as (server, port):
        env = {"HOME": home, "PUTTYDIR": home, "XDG_CONFIG_HOME": home, "TMPDIR": home,
               "PATH": "/usr/bin:/bin", "LC_ALL": "C"}
        args = [str(exe), "-batch", "-noagent"]
        if mode == 'plink':
            args += ["-ssh", "-2", "-t", "-P", port, "-a", HOST]
        elif mode == 'psftp':
            args += ["-2", "-P", port, "-l", "test", HOST]
        else:
            args += ["-ssh", "-2", "-P", port, "-"+mode,
                     "test@"+HOST+":/fixture.txt", os.path.join(home, "out.txt")]
        with child(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, env=env) as proc:
            conn, addr = server.accept()
            with conn:
                check(addr[0] == HOST, "unexpected peer")
                conn.settimeout(TIMEOUT)
                conn.sendall(b"SSH-2.0-BuTTY_local_test\r\n")
                client_banner(conn, mode)
            check(proc.wait(timeout=TIMEOUT) > 0, mode+" should report the deliberate early close")
    print(f"PASS {exe.name} ({mode}) SSH version exchange, intentional disconnect before authentication", flush=True)


def conversion_test(tool):
    with tempfile.TemporaryDirectory(prefix="butty-convert-") as folder:
        env = {"HOME": folder, "PUTTYDIR": folder, "PATH": "/usr/bin:/bin", "LC_ALL": "C"}
        def run(*args):
            return subprocess.run([str(tool), *args], env=env, cwd=folder, stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True, timeout=15).stdout
        # Synthetic unregistered fixture. No account, ssh-agent or user file is involved.
        run("-t","ed25519","-q","-C","BuTTY test","--new-passphrase","/dev/null","-o","test.ppk")
        run("test.ppk","-O","private-openssh-new","-o","converted")
        run("converted","-O","private","-o","restored.ppk")
        prints=[run(name,"-l","-E","sha256").split()[2] for name in ("test.ppk","converted","restored.ppk")]
        check(len(set(prints))==1 and prints[0].startswith(b"SHA256:"),"key conversion mismatch")
    print("PASS PuTTYgen synthetic PPK/OpenSSH/PPK round trip",flush=True)


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    helper = Path(sys.argv[1]).resolve(strict=True)
    plink = Path(sys.argv[2]).resolve(strict=True) if len(sys.argv) == 3 else helper.with_name("plink")
    for protocol in ("raw", "telnet"):
        console_test(helper, protocol)
        console_test(helper, protocol, reset=True)
    if plink.is_file():
        parallel_login_test(helper.with_name("butty-login"))
        ssh_test(plink,"plink")
        for mode in ("scp","sftp"):
            ssh_test(plink.with_name("pscp"), mode)
        ssh_test(plink.with_name("psftp"),"psftp")
        conversion_test(plink.with_name("puttygen"))
    else:
        print("SKIP Plink: no sibling executable (supply the second argument to require it)")
