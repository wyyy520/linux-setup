"""Syntax and bootstrap regressions, without installing software on the host."""
import ast
from pathlib import Path
import re
import shutil
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]
BASH = shutil.which("bash")
if BASH is None:
    git = shutil.which("git")
    if git:
        candidate = Path(git).parent.parent / "bin/bash.exe"
        if candidate.exists():
            BASH = str(candidate)


class ScriptAudit(unittest.TestCase):
    def run_bash(self, source, *arguments):
        if BASH is None:
            self.skipTest("Bash unavailable")
        return subprocess.run([BASH, *arguments], input=source, text=True,
                              capture_output=True, cwd=ROOT, timeout=20)

    def test_shell_syntax(self):
        for name in ("fedora-setup.sh", "fedora-terminal.sh", "install-control.sh"):
            with self.subTest(file=name):
                result = self.run_bash((ROOT / name).read_text(encoding="utf-8"), "-n")
                self.assertEqual(result.returncode, 0, result.stderr)

    def test_python_and_embedded_python_syntax(self):
        for path in (ROOT / "install-control.py", *sorted((ROOT / "tests").glob("*.py"))):
            ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
        source = (ROOT / "fedora-setup.sh").read_text(encoding="utf-8")
        blocks = list(re.finditer(r"<<'(?P<tag>PY|CAELESTIA_PY)'\n(?P<code>.*?)^(?P=tag)$",
                                  source, re.M | re.S))
        self.assertGreaterEqual(len(blocks), 3)
        for block in blocks:
            ast.parse(block["code"], filename="fedora-setup.sh/" + block["tag"])

    def test_generated_shell_wrappers(self):
        for name, marker in (("fedora-setup.sh", "WRAPPER"),
                             ("install-control.sh", "CONTROL_WRAPPER")):
            source = (ROOT / name).read_text(encoding="utf-8")
            code = source.split("<<'" + marker + "'\n", 1)[1].split("\n" + marker, 1)[0]
            result = self.run_bash(code, "-n")
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_scripts_use_lf_without_bom(self):
        for name in ("fedora-setup.sh", "fedora-terminal.sh", "install-control.sh", "install-control.py"):
            data = (ROOT / name).read_bytes()
            self.assertFalse(data.startswith(b"\xef\xbb\xbf"), name)
            self.assertNotIn(b"\r", data, name)

    def bootstrap(self, name, installed, cn):
        source = (ROOT / name).read_text(encoding="utf-8")
        function = re.search(r"^bootstrap_packages\(\) \{\n.*?^\}", source, re.M | re.S)
        self.assertIsNotNone(function)
        header = f"set -Eeuo pipefail\ncn_mode={cn}\n"
        header += 'rpm() { [[ " $installed " == *" $2 "* ]]; }\n'
        header += 'sudo() { printf "DNF <%s>\\n" "$@"; }\n'
        header += "installed=" + repr(installed) + "\n"
        return self.run_bash(header + function.group() + "\nbootstrap_packages curl python3\n")

    def test_installed_bootstrap_dependencies_skip_dnf(self):
        for name in ("fedora-setup.sh", "fedora-terminal.sh"):
            result = self.bootstrap(name, "curl python3", 0)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout, "")

    def test_bootstrap_only_installs_missing_packages(self):
        for name in ("fedora-setup.sh", "fedora-terminal.sh"):
            result = self.bootstrap(name, "curl", 0)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("<python3>", result.stdout)
            self.assertNotIn("<curl>", result.stdout)
            self.assertNotIn("tuna.tsinghua", result.stdout)

    def test_cn_bootstrap_uses_mirror_with_literal_release_variables(self):
        for name in ("fedora-setup.sh", "fedora-terminal.sh"):
            result = self.bootstrap(name, "curl", 1)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("tuna.tsinghua.edu.cn", result.stdout)
            self.assertIn("$releasever", result.stdout)
            self.assertIn("$basearch", result.stdout)

    def test_kde_repair_rechecks_after_upgrade_and_stops_after_skip(self):
        source = (ROOT / "fedora-setup.sh").read_text(encoding="utf-8")
        functions = source[source.index("repair_kde_libraries() {"):
                           source.index("# Detect a pre-existing broken login stack")]
        for skipped in (False, True):
            with self.subTest(skipped=skipped):
                script = """set -Eeuo pipefail
broken=1
backup_dir=/test-backup
check_kde_linkage() { [[ $broken == 0 ]]; }
step() { :; }
die() { printf '%s\\n' "$*"; exit 1; }
rpm() { printf '%s\\n' kf6-kcoreaddons.x86_64 qt6-qtbase.x86_64 plasma-workspace.x86_64 git.x86_64; }
controlled_dnf() {
    [[ $* == 'upgrade -y kf6-kcoreaddons.x86_64 qt6-qtbase.x86_64 plasma-workspace.x86_64' ]]
    broken=0
    printf 'repaired\\n'
}
"""
                if skipped:
                    script += 'run_component() { printf "skipped\\n"; }\n'
                else:
                    script += 'run_component() { shift; "$@"; }\n'
                result = self.run_bash(script + functions + '\nensure_kde_libraries\nprintf "finished\\n"\n')
                self.assertEqual(result.returncode, 1 if skipped else 0, result.stderr)
                if skipped:
                    self.assertNotIn("finished", result.stdout)
                    self.assertIn("kde-linkage.log", result.stdout)
                else:
                    self.assertIn("repaired", result.stdout)
                    self.assertIn("finished", result.stdout)

    def test_kde_linkage_check_detects_missing_symbols(self):
        source = (ROOT / "fedora-setup.sh").read_text(encoding="utf-8")
        function = source[source.index("check_kde_linkage() {"):
                          source.index("repair_kde_libraries() {")]
        # Use Bash itself as an existing executable on both test platforms.
        function = re.sub(r"for program in .*?; do", 'for program in "$BASH"; do',
                          function, count=1, flags=re.S)
        script = """set -Eeuo pipefail
backup_dir=$(mktemp -d)
trap 'rm -rf -- "$backup_dir"' EXIT
ldd() { printf '%s\\n' 'undefined symbol: missing_kde_function'; }
""" + function + '\ncheck_kde_linkage\n'
        result = self.run_bash(script)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("kde-linkage.log", result.stderr)


if __name__ == "__main__":
    unittest.main()
