#!/usr/bin/env python3
"""Local PTY tests for butty-login. The only executed backend is a stub."""
import json
import os
from pathlib import Path
import pty
import select
import shutil
import subprocess
import sys
import tempfile
import termios
import time
import unittest

HELPER = None
PROMPT = b'login as: '
OPTIONS = ['-ssh', '-2', '-P', '2200', '-i', '/test/key with spaces.ppk', 'router.invalid']


def tty_state(fd):
    attrs = termios.tcgetattr(fd)
    # Darwin may set PENDIN when canonical processing is restored.
    attrs[3] &= ~getattr(termios, 'PENDIN', 0)
    return attrs


class LoginTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = tempfile.TemporaryDirectory(prefix='butty-login-')
        cls.root = Path(cls.work.name)
        cls.binary = cls.root / 'app' / 'butty-login'
        cls.binary.parent.mkdir()
        if HELPER is not None:
            shutil.copy2(HELPER, cls.binary)
        else:
            source = Path(__file__).resolve().parents[1] / "Tools/login.c"
            subprocess.run(["/usr/bin/clang", "-std=c11", "-O2", str(source),
                            "-o", str(cls.binary)], check=True)
        cls.plink = cls.binary.with_name('plink')
        cls.plink.write_text(
            f'#!{sys.executable}\n'
            'import json, sys\n'
            'print("ARGS=" + json.dumps(sys.argv[1:]))\n')
        cls.plink.chmod(0o755)
        cls.alias = cls.root / 'alias'
        cls.alias.symlink_to(cls.binary)
        decoy = cls.root / 'plink'
        decoy.write_text(f'#!{sys.executable}\nprint("WRONG PLINK")\n')
        decoy.chmod(0o755)

    @classmethod
    def tearDownClass(cls):
        cls.work.cleanup()

    def check_prompt(self, *chunks, client='plink'):
        master, slave = pty.openpty()
        try:
            before = tty_state(slave)
            env = {'HOME': str(self.root), 'PATH': str(self.root), 'TMPDIR': str(self.root)}
            with subprocess.Popen([str(self.alias), client, *OPTIONS], stdin=slave,
                                  stdout=slave, stderr=slave, cwd=self.root, env=env) as proc:
                try:
                    output = b''
                    while len(output) < len(PROMPT):
                        self.assertTrue(select.select([master], [], [], 4)[0], 'Prompt timeout')
                        output += os.read(master, 1024)
                    self.assertEqual(output, PROMPT)
                    for i, chunk in enumerate(chunks):
                        if i:
                            time.sleep(0.02)
                        self.assertEqual(os.write(master, chunk), len(chunk))
                    # TCSAFLUSH on Darwin can wait for the master to drain
                    # the echo before the child can restore its terminal.
                    deadline = time.monotonic() + 4
                    while True:
                        if time.monotonic() >= deadline:
                            self.fail(f'Child timeout: {output[:360]!r}')
                        if select.select([master], [], [], 0.03)[0]:
                            output += os.read(master, 4096)
                        elif proc.poll() is not None:
                            break
                    code = proc.returncode
                finally:
                    if proc.poll() is None:
                        proc.kill()
            self.assertEqual(tty_state(slave), before, 'Terminal state changed')
            self.assertNotIn(b'WRONG PLINK', output)
            return code, output[len(PROMPT):]
        finally:
            os.close(master)
            os.close(slave)

    def test_echo_and_arguments(self):
        for user in (b'Network.ops-42_+abc', b'x' * 255):
            with self.subTest(size=len(user)):
                code, output = self.check_prompt(user + b'\r')
                self.assertEqual(code, 0, output)
                self.assertTrue(output.startswith(user + b'\r\nARGS='), output)
                self.assertEqual(json.loads(output.split(b'ARGS=', 1)[1]),
                                 ['-l', user.decode()] + OPTIONS)

    def test_edit_before_submit(self):
        code, output = self.check_prompt(b'testX\x7fY\b1\n')
        self.assertEqual(code, 0, output)
        self.assertEqual(json.loads(output.split(b'ARGS=', 1)[1]), ['-l', 'test1'] + OPTIONS)

    def test_invalid_and_cancelled(self):
        for text in (b'\r', b'-root\n', b'x' * 256 + b'\n', b'user\x00x\n',
                     b'two words\n', b'bad\x1b[2m\n', b'user@host\n', b'name;\n',
                     b'\xc3\xa7\n', b'alice\x03', b'alice\x04'):
            with self.subTest(text=text[:20]):
                code, output = self.check_prompt(text)
                self.assertNotEqual(code, 0)
                self.assertNotIn(b'ARGS=', output)

    def test_pasted_extra_lines(self):
        for chunks in ((b'alice\nextra\n',), (b'alice\r', b'extra\r')):
            code, output = self.check_prompt(*chunks)
            self.assertNotEqual(code, 0)
            self.assertNotIn(b'ARGS=', output)
            self.assertNotIn(b'extra', output)

    def test_unknown_client_and_no_tty(self):
        for client in ('../plink', 'plink', 'openssh'):
            result = subprocess.run([str(self.binary), client, *OPTIONS], input=b'alice\n',
                                    capture_output=True, timeout=4)
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn(b'ARGS=', result.stdout)

    def test_no_sibling_fallback(self):
        isolated = self.root / 'missing' / 'butty-login'
        isolated.parent.mkdir()
        shutil.copy2(self.binary, isolated)
        for symlink in (False, True):
            if symlink:
                isolated.with_name('plink').symlink_to(self.plink)
            result = subprocess.run([str(isolated), 'plink', *OPTIONS], input=b'alice\n',
                                    capture_output=True, timeout=4)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(b'Bundled Plink is unavailable', result.stderr)


if __name__ == '__main__':
    if len(sys.argv) > 1 and not sys.argv[1].startswith('-'):
        HELPER = Path(sys.argv.pop(1)).resolve(strict=True)
    unittest.main()
