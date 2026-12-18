"""Offline regression tests. Run python3 -m unittest discover -s tests -v."""
import contextlib
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("install_control", ROOT / "install-control.py")
control = importlib.util.module_from_spec(spec)
platform_stubs = {name: mock.Mock() for name in ("fcntl", "termios", "tty", "pty")} if os.name == "nt" else {}
with mock.patch.dict(sys.modules, platform_stubs):
    spec.loader.exec_module(control)


class NetworkArguments(unittest.TestCase):
    def setUp(self):
        self.environment = mock.patch.dict(os.environ, {
            "FEDORA_GITHUB_PROXY": "https://proxy.example",
            "GIT_CONFIG_COUNT": "2",
            "GIT_CONFIG_KEY_0": "url.https://proxy.example/https://github.com/.insteadOf",
            "GIT_CONFIG_VALUE_0": "https://github.com/",
            "GIT_CONFIG_KEY_1": "safe.directory",
            "GIT_CONFIG_VALUE_1": "/existing/repo",
        })
        self.environment.start()
        self.addCleanup(self.environment.stop)

    def test_direct_removes_previous_proxy_and_preserves_other_git_settings(self):
        command, environment = control.command_for("git", ["clone", "https://proxy.example/https://github.com/a/b", "/a path"], "direct")
        self.assertEqual(command[-2:], ["https://github.com/a/b", "/a path"])
        self.assertEqual(environment["GIT_CONFIG_COUNT"], "2")
        self.assertEqual(environment["GIT_CONFIG_KEY_0"], "safe.directory")
        self.assertEqual(environment["GIT_CONFIG_KEY_1"], "url.https://github.com/.insteadOf")
        self.assertEqual(environment["GIT_CONFIG_VALUE_1"], "https://proxy.example/https://github.com/")

    def test_cn_rewrites_once_and_covers_git_subprocesses(self):
        command, environment = control.command_for("git", ["clone", "--recurse-submodules", "https://github.com/a/b", "/target"], "cn")
        self.assertEqual(command[-2], "https://github.com/a/b")
        self.assertEqual(environment["GIT_CONFIG_COUNT"], "2")
        self.assertEqual(environment["GIT_CONFIG_VALUE_1"], "https://github.com/")

    def test_reverse_rewrite_does_not_accumulate_after_network_switch(self):
        _, first = control.command_for("git", ["pull"], "direct")
        with mock.patch.dict(os.environ, first, clear=True):
            _, second = control.command_for("git", ["pull"], "cn")
        self.assertEqual(second["GIT_CONFIG_COUNT"], "2")
        self.assertEqual(second["GIT_CONFIG_KEY_1"],
                         "url.https://proxy.example/https://github.com/.insteadOf")

    def test_existing_proxy_origin_resolves_to_official_url_offline(self):
        git = shutil.which("git")
        if git is None:
            self.skipTest("Git unavailable")
        with tempfile.TemporaryDirectory() as temporary:
            subprocess.run([git, "init", temporary], check=True, capture_output=True)
            subprocess.run([git, "-C", temporary, "remote", "add", "origin",
                            "https://proxy.example/https://github.com/a/b.git"],
                           check=True, capture_output=True)
            command, environment = control.command_for(
                "git", ["-C", temporary, "ls-remote", "--get-url", "origin"], "direct")
            result = subprocess.run([git, *command[1:]], env=environment,
                                    check=True, capture_output=True, text=True)
            self.assertEqual(result.stdout.strip(), "https://github.com/a/b.git")

    def test_authenticated_requests_use_original_url(self):
        command, _ = control.command_for("curl", ["-H", "Authorization: Bearer test", "https://api.github.com/a"], "cn")
        self.assertEqual(command[-1], "https://api.github.com/a")

    def test_dnf_download_and_apply_share_repos(self):
        download, _ = control.command_for("dnf", ["install", "--refresh", "-y", "kitty"], "cn")
        apply, _ = control.command_for("dnf-apply", ["install", "--refresh", "-y", "kitty"], "cn")
        self.assertIn("--downloadonly", download)
        self.assertNotIn("--cacheonly", download)
        self.assertIn("--cacheonly", apply)
        self.assertNotIn("--refresh", apply)
        self.assertEqual(download[3:9], apply[3:9])
        self.assertTrue(any("tuna.tsinghua" in arg for arg in download))

    def test_dnf_direct_uses_official_redirector(self):
        command, _ = control.command_for("dnf", ["install", "kitty"], "direct")
        self.assertTrue(any("download.fedoraproject.org" in arg for arg in command))
        self.assertFalse(any("tuna.tsinghua" in arg for arg in command))

    def test_registries_switch(self):
        for mode, npm_host, pip_host in (("cn", "npmmirror", "tuna.tsinghua"), ("direct", "npmjs", "pypi.org")):
            with self.subTest(mode=mode):
                command, _ = control.command_for("npm", ["pack", "bun"], mode)
                self.assertIn(npm_host, command[-1])
                _, environment = control.command_for("pip", ["download", "uv"], mode)
                self.assertIn(pip_host, environment["PIP_INDEX_URL"])

    def test_chrome_switches_domains(self):
        for mode, expected in (("cn", "https://dl.google.cn/a.rpm"), ("direct", "https://dl.google.com/a.rpm")):
            command, _ = control.command_for("curl", ["https://dl.google.com/a.rpm"], mode)
            self.assertEqual(command[-1], expected)

    def test_download_log_omits_credentials_and_query(self):
        label = control.download_label("curl", ["-H", "Authorization: Bearer secret",
            "https://user:password@github.com/a/b?token=secret"])
        self.assertEqual(label, "curl github.com/a/b")

    def test_clone_target_ignores_options_after_the_destination(self):
        destination = control.clone_destination(["clone", "https://github.com/a/b.git",
            "/a path/checkout", "--branch", "main"])
        self.assertEqual(destination, Path("/a path/checkout").absolute())
        self.assertIsNone(control.clone_destination(["-C", "/a path", "pull", "--ff-only"]))

    def test_clone_cleanup_respects_git_working_directory(self):
        destination = control.clone_destination([
            "-C", "parent", "-Cchild", "clone", "https://github.com/a/b.git", "checkout"])
        self.assertEqual(destination, (Path.cwd() / "parent" / "child" / "checkout").absolute())


class DownloadLifecycle(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.state = Path(temporary.name)
        (self.state / "network").write_text("direct")
        self.keyboard = mock.patch.object(control, "keyboard", lambda enabled: contextlib.nullcontext(None))
        self.keyboard.start()
        self.addCleanup(self.keyboard.stop)

    def test_status_messages_do_not_pollute_captured_json(self):
        import io
        output = io.StringIO()
        process = mock.Mock(returncode=0)
        process.poll.return_value = 0
        with contextlib.redirect_stdout(output), mock.patch.object(control.subprocess, "Popen", return_value=process):
            self.assertEqual(control.run_download(self.state, "curl", ["https://api.github.com/a"]), 0)
        self.assertEqual(output.getvalue(), "")

    def test_skip_reaps_process_and_removes_only_new_clone(self):
        target = self.state / "clone"
        process = mock.Mock(pid=123)
        process.poll.return_value = None

        def launch(*args, **kwargs):
            target.mkdir()
            (target / "partial").write_text("partial")
            next(self.state.glob("job-*")).with_suffix(".event").write_text("skip")
            return process

        with mock.patch.object(control.subprocess, "Popen", side_effect=launch), \
                mock.patch.object(control, "stop_download") as stop, \
                mock.patch.object(control.time, "sleep"):
            result = control.run_download(self.state, "git", ["clone", "https://github.com/a/b", str(target)])
        self.assertEqual(result, 125)
        self.assertFalse(target.exists())
        self.assertTrue(stop.called)
        self.assertFalse(list(self.state.glob("job-*")))

    def test_switch_restarts_same_download_with_new_url(self):
        first = mock.Mock(pid=123)
        first.poll.return_value = None
        second = mock.Mock(pid=124, returncode=0)
        second.poll.return_value = 0
        calls = []

        def launch(command, **kwargs):
            calls.append(command)
            if len(calls) == 1:
                (self.state / "network").write_text("cn")
                return first
            return second

        with mock.patch.object(control.subprocess, "Popen", side_effect=launch), \
                mock.patch.object(control, "stop_download"), \
                mock.patch.object(control.time, "sleep"), \
                mock.patch.dict(os.environ, {"FEDORA_GITHUB_PROXY": "https://proxy.example"}):
            self.assertEqual(control.run_download(self.state, "curl", ["-o", "a file", "https://github.com/a/b"]), 0)
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0][-1], "https://github.com/a/b")
        self.assertEqual(calls[1][-1], "https://proxy.example/https://github.com/a/b")
        self.assertEqual(calls[1][-2], "a file")

    def test_existing_checkout_survives_skip(self):
        target = self.state / "checkout"
        target.mkdir()
        (target / "user-file").write_text("keep")
        process = mock.Mock(pid=123)
        process.poll.return_value = None

        def launch(*args, **kwargs):
            next(self.state.glob("job-*")).with_suffix(".event").write_text("skip")
            return process

        with mock.patch.object(control.subprocess, "Popen", side_effect=launch), \
                mock.patch.object(control, "stop_download"), \
                mock.patch.object(control.time, "sleep"):
            self.assertEqual(control.run_download(self.state, "git", ["-C", str(target), "pull", "--ff-only"]), 125)
        self.assertEqual((target / "user-file").read_text(), "keep")


class MenuRelay(unittest.TestCase):
    def test_download_keys_are_relayed_through_state(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            (directory / "network").write_text("direct")
            (directory / "job-test").write_text('{"label": "test"}')
            process = mock.Mock()
            process.poll.side_effect = [None, None, 0, 0]
            process.wait.return_value = 0

            def launch(command, **kwargs):
                self.assertEqual(command[-2:], ["sh", "installer.sh"])
                kwargs["preexec_fn"]()
                return process

            with mock.patch.object(control, "keyboard", lambda enabled: contextlib.nullcontext(42)), \
                    mock.patch.object(control.pty, "openpty", return_value=(10, 11)), \
                    mock.patch.object(control.fcntl, "ioctl") as ioctl, \
                    mock.patch.object(control.os, "setsid", create=True), \
                    mock.patch.object(control.os, "close"), \
                    mock.patch.object(control.os, "read", side_effect=[b"s", b"q"]), \
                    mock.patch.object(control.os, "write"), \
                    mock.patch.object(control.select, "select", return_value=([42], [], [])), \
                    mock.patch.object(control.subprocess, "Popen", side_effect=launch):
                self.assertEqual(control.relay(directory, ["sh", "installer.sh"]), 0)
                ioctl.assert_any_call(0, control.termios.TIOCSCTTY, 0)
            self.assertEqual((directory / "network").read_text(), "cn")
            self.assertEqual((directory / "job-test.event").read_text(), "skip")


@unittest.skipUnless(os.name == "posix", "Requires a Linux PTY")
class TerminalKeys(unittest.TestCase):
    def test_s_retries_and_q_skips_from_a_real_terminal(self):
        import pty
        import select
        import signal

        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            (directory / "network").write_text("direct")
            child_code = f"""
import importlib.util, os, sys
from pathlib import Path
spec = importlib.util.spec_from_file_location('control', {str(ROOT / 'install-control.py')!r})
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
module.command_for = lambda kind, args, mode: ([sys.executable, '-u', '-c', 'import time; time.sleep(30)'], os.environ.copy())
sys.exit(module.run_download(Path({temporary!r}), 'curl', ['https://github.com/a/b']))
"""
            pid, descriptor = pty.fork()
            if pid == 0:
                os.execv(sys.executable, [sys.executable, "-u", "-c", child_code])
            output = b""
            status = None
            try:
                for expected, key in ((b"Network direct", b"s"), (b"Network cn", b"q")):
                    deadline = time.monotonic() + 10
                    while expected not in output and time.monotonic() < deadline:
                        if select.select([descriptor], [], [], 0.2)[0]:
                            output += os.read(descriptor, 8192)
                    self.assertIn(expected, output)
                    os.write(descriptor, key)
                deadline = time.monotonic() + 10
                while time.monotonic() < deadline:
                    ended, status_value = os.waitpid(pid, os.WNOHANG)
                    if ended:
                        status = status_value
                        break
                    time.sleep(0.1)
                self.assertIsNotNone(status)
                self.assertEqual(os.waitstatus_to_exitcode(status), 125)
                self.assertEqual((directory / "network").read_text(), "cn")
                self.assertFalse(list(directory.glob("job-*")))
            finally:
                os.close(descriptor)
                if status is None:
                    os.kill(pid, signal.SIGTERM)
                    os.waitpid(pid, 0)


class ShellComponents(unittest.TestCase):
    def test_component_failure_and_skip_stop_before_configuration(self):
        bash = shutil.which("bash")
        if not bash and os.name == "nt":
            git = shutil.which("git")
            if git:
                candidate = Path(git).parent.parent / "bin/bash.exe"
                if candidate.exists():
                    bash = str(candidate)
        if not bash:
            self.skipTest("Bash unavailable")
        with tempfile.TemporaryDirectory() as temporary:
            script = Path(temporary) / "test.sh"
            script.write_text("""set -Eeuo pipefail
source ./install-control.sh
FEDORA_INSTALL_CONTROL="$PWD/install-control.sh"
control_initialize direct
trap 'rm -rf -- "$FEDORA_CONTROL_STATE"' EXIT
check_value='spaces and values'
okay() { [[ $check_value == 'spaces and values' ]]; printf 'worker-ok\\n'; }
bad() { false; printf 'must-never-run\\n'; }
skip() { return 125; printf 'must-never-run\\n'; }
run_component okay okay
run_component bad bad
run_component skip skip
rpm() { return 1; }
controlled_dnf() {
    if [[ $* == *kitty* ]]; then return 125; fi
    printf 'rpm-completed %s\\n' "$*"
}
controlled_dnf_group install -y kitty zsh
controlled_dnf_group install -y kitty fzf
control_summary
""", encoding="utf-8", newline="\n")
            result = subprocess.run([bash, script.as_posix()], cwd=ROOT, capture_output=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stderr.decode(errors="replace"))
        self.assertIn(b"worker-ok", result.stdout)
        self.assertIn(b"failed(1)\tbad", result.stdout)
        self.assertIn(b"skipped\tskip", result.stdout)
        self.assertNotIn(b"must-never-run", result.stdout)
        self.assertIn(b"rpm-completed install -y zsh", result.stdout)
        self.assertIn(b"rpm-completed install -y fzf", result.stdout)
        self.assertEqual(result.stdout.count(b"skipped\tCaelestia/kitty"), 2)


if __name__ == "__main__":
    unittest.main()
