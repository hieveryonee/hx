#!/usr/bin/env python3
"""Integration tests for hx on an isolated tmux server (never touches live sessions)."""
from __future__ import annotations

import os
import shutil
import signal
import subprocess
import tempfile
import time
import unicodedata
import uuid
from pathlib import Path

import unittest

REPO = Path(__file__).resolve().parent.parent
REAL_TMUX = shutil.which("tmux") or str(Path.home() / ".local/bin/tmux")


def disp_width(s: str) -> int:
    return sum(2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in s)


@unittest.skipUnless(Path(REAL_TMUX).exists(), "tmux is required")
class HxIntegrationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="hx-test-")
        self.root = Path(self.tmp.name)
        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir(parents=True)
        for name in ("hx-pick", "hx-table", "hx-desc", "hx-desc-ollama"):
            dst = self.bin_dir / name
            shutil.copy2(REPO / "bin" / name, dst)
            dst.chmod(0o755)
        self.socket = "hxtest_" + uuid.uuid4().hex[:10]
        wrapper = self.bin_dir / "tmux"
        wrapper.write_text(f'#!/usr/bin/env bash\nexec "{REAL_TMUX}" -L "{self.socket}" "$@"\n', encoding="utf-8")
        wrapper.chmod(0o755)

        self.env = os.environ.copy()
        self.env.pop("TMUX", None)
        self.env.pop("HX_DESC_BIN", None)
        self.env.update({
            "PATH": str(self.bin_dir) + os.pathsep + self.env.get("PATH", ""),
            "HX_BIN_DIR": str(self.bin_dir),
            "XDG_CACHE_HOME": str(self.root / "cache"),
            "HX_DESC_OFF": "1",
            "TERM": "xterm-256color",
            "SHELL": "/bin/bash",
        })

    def tearDown(self) -> None:
        self.tmux("kill-server", check=False)
        self.tmp.cleanup()

    def tmux(self, *args: str, check: bool = True) -> subprocess.CompletedProcess:
        return subprocess.run(
            [str(self.bin_dir / "tmux"), *args],
            env=self.env, text=True, capture_output=True, check=check, timeout=20,
        )

    def test_command_contract(self) -> None:
        script = self.root / "contract.sh"
        script.write_text(f"""set -eu
export HX_BIN_DIR="{self.bin_dir}"
export HX_DESC_OFF=1
source "{REPO}/shell/hx.bash"
_hx_go() {{ printf 'GO:%s\\n' "$1"; }}
fail_expect() {{ if "$@" >/dev/null 2>&1; then echo "expected failure: $*" >&2; exit 1; fi; }}

[ "$(hx -n alpha)" = "GO:alpha" ]
[ "$(hx -n beta)" = "GO:beta" ]
[ "$(hx alpha)" = "GO:alpha" ]
[ "$(hx 1)" = "GO:alpha" ]
fail_expect hx missing-session
[ "$(hx-pick --names | wc -l)" -eq 2 ]
fail_expect hx 99
fail_expect hx -n 123
fail_expect hx -n quit
fail_expect hx -n -dash
if hx --bogus >/dev/null 2>&1; then exit 1; else [ $? -eq 2 ]; fi
fail_expect hx -k
hx --desc alpha "手动测试简介" >/dev/null
[ "$(hx-desc --cached alpha)" = "手动测试简介" ]
hx --desc-clear alpha >/dev/null
fail_expect hx --desc "无名字时不能乱写"
[ -z "$(hx-desc --cached alpha)" ]
hx -k alpha >/dev/null
[ "$(hx-pick --names)" = "beta" ]
""", encoding="utf-8")
        r = subprocess.run(["bash", str(script)], env=self.env, text=True, capture_output=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_alignment_and_listing(self) -> None:
        self.tmux("new-session", "-d", "-s", "中文项目", "-c", str(self.root), "--", "bash")
        self.tmux("new-session", "-d", "-s", "alpha-very-long-name", "-c", str(self.root), "--", "sleep", "300")
        names = self.tmux("list-sessions", "-F", "#{session_name}").stdout.splitlines()
        self.assertEqual(len(names), 2)

        r = subprocess.run([str(self.bin_dir / "hx-pick"), "--name", "1"], env=self.env,
                           text=True, capture_output=True)
        self.assertEqual(r.returncode, 0)
        self.assertIn(r.stdout.strip(), names)
        self.assertNotEqual(subprocess.run([str(self.bin_dir / "hx-pick"), "--name", "0"], env=self.env).returncode, 0)
        self.assertNotEqual(subprocess.run([str(self.bin_dir / "hx-pick"), "--name", "99"], env=self.env).returncode, 0)

        plain = subprocess.run([str(self.bin_dir / "hx-pick"), "--list", "--plain", "--no-desc"],
                               env=self.env, text=True, capture_output=True)
        self.assertEqual(plain.returncode, 0, plain.stderr)
        self.assertIn("中文项目", plain.stdout)
        row = next(line for line in plain.stdout.splitlines() if "中文项目" in line)
        self.assertNotIn("你在", row, "outside tmux there is no current client session")

        now = str(int(time.time()))
        rows = "\n".join([
            f"中文项目\t0\t{now}\t{now}\t{self.root}/很长很长的中文目录测试路径/子目录\tbash\t简介A",
            f"alpha-very-long-name-123456\t1\t{now}\t{now}\t{self.root}/deep/path/another/segment\tpython3\t简介B",
            f"short\t0\t{now}\t{now}\t/tmp\tbash\t",
        ]) + "\n"
        t = subprocess.run([str(self.bin_dir / "hx-table")], input=rows, env=self.env,
                           text=True, capture_output=True)
        self.assertEqual(t.returncode, 0, t.stderr)
        lines = t.stdout.splitlines()
        widths = [disp_width(line.split("\t", 1)[1]) for line in lines]
        self.assertEqual(len(set(widths)), 1, f"table columns misaligned: {lines}")
        self.assertIn("…", t.stdout)

    def test_real_client_hangup_keeps_work_running(self) -> None:
        hb = self.root / "heartbeat.log"
        stop = self.root / "stop"
        loop_cmd = f"while [ ! -f '{stop}' ]; do echo tick >> '{hb}'; sleep 0.1; done"
        self.tmux("new-session", "-d", "-s", "keepalive", "--", "bash", "-c", loop_cmd)

        client_cmd = f"{self.bin_dir / 'tmux'} attach -t keepalive"
        typescript = self.root / "typescript.log"
        proc = subprocess.Popen(
            ["script", "-qfc", client_cmd, str(typescript)],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env=self.env, start_new_session=True,
        )
        try:
            deadline = time.time() + 6
            attached = False
            while time.time() < deadline:
                out = self.tmux("list-clients", "-F", "#{client_session}", check=False).stdout
                if "keepalive" in out.splitlines():
                    attached = True
                    break
                if proc.poll() is not None:
                    break
                time.sleep(0.2)
            log_text = typescript.read_text(errors="replace")[-800:] if typescript.exists() else ""
            self.assertTrue(attached, f"tmux client never attached through a pty; rc={proc.poll()}; log={log_text!r}")
            self.assertTrue(hb.exists())

            client_pid = int(self.tmux("list-clients", "-F", "#{client_pid}").stdout.strip().splitlines()[0])
            pgid = os.getpgid(client_pid)
            self.assertNotEqual(pgid, os.getpgrp(), "refusing to signal the test runner's own process group")
            os.killpg(pgid, signal.SIGHUP)
            proc.wait(timeout=6)
            try:
                if proc.stdin:
                    proc.stdin.close()
            except Exception:
                pass

            deadline = time.time() + 6
            while time.time() < deadline:
                out = self.tmux("list-clients", "-F", "#{client_session}", check=False).stdout
                if not out.strip():
                    break
                time.sleep(0.2)
            self.assertEqual(self.tmux("list-clients", "-F", "#{client_session}", check=False).stdout.strip(), "")
            self.assertEqual(self.tmux("has-session", "-t", "keepalive", check=False).returncode, 0)

            before = len(hb.read_text().splitlines())
            time.sleep(1.0)
            after = len(hb.read_text().splitlines())
            self.assertGreater(after, before, "session survived on server but foreground work stopped")
        finally:
            try:
                if proc.stdin:
                    proc.stdin.close()
            except Exception:
                pass
            if proc.poll() is None:
                proc.kill()
            stop.write_text("stop", encoding="utf-8")

    def test_installer_is_idempotent_and_uninstalls_cleanly(self) -> None:
        fake_home = self.root / "home"
        fake_home.mkdir()
        env = dict(self.env, HOME=str(fake_home))
        (fake_home / ".bashrc").write_text("# existing bashrc\n", encoding="utf-8")
        (fake_home / ".tmux.conf").write_text("# existing tmux conf\n", encoding="utf-8")

        for _ in range(2):
            r = subprocess.run([str(REPO / "install.sh"), "--bin-dir", str(fake_home / ".local/bin"),
                                "--data-dir", str(fake_home / ".local/share/hx")],
                               env=env, text=True, capture_output=True)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        bashrc = (fake_home / ".bashrc").read_text(encoding="utf-8")
        tmuxconf = (fake_home / ".tmux.conf").read_text(encoding="utf-8")
        self.assertEqual(bashrc.count("# >>> hx session persistence >>>"), 1)
        self.assertEqual(tmuxconf.count("# >>> hx session persistence >>>"), 1)
        self.assertTrue((fake_home / ".local/bin/hx-pick").exists())

        u = subprocess.run([str(REPO / "uninstall.sh"), "--bin-dir", str(fake_home / ".local/bin"),
                            "--data-dir", str(fake_home / ".local/share/hx")],
                           env=env, text=True, capture_output=True)
        self.assertEqual(u.returncode, 0, u.stdout + u.stderr)
        self.assertNotIn("# >>> hx session persistence >>>", (fake_home / ".bashrc").read_text(encoding="utf-8"))
        self.assertFalse((fake_home / ".local/bin/hx-pick").exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
