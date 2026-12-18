#!/usr/bin/env python3
"""Download controls shared by the Fedora scripts and the Caelestia adapter."""
import contextlib
import fcntl
import json
import os
from pathlib import Path
import pty
import select
import shutil
import signal
import subprocess
import sys
import termios
import time
import tty
import uuid
from urllib.parse import urlsplit


def download_label(kind, arguments):
    for argument in arguments:
        if argument.startswith("https://"):
            url = urlsplit(argument)
            return kind + " " + (url.hostname or "") + url.path
    return kind


def process_start(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[19]
    except (OSError, IndexError):
        return None


def clone_destination(arguments):
    if "clone" not in arguments:
        return None
    working_directory = Path.cwd()
    prefix = iter(arguments[:arguments.index("clone")])
    for argument in prefix:
        directory = None
        if argument == "-C":
            directory = next(prefix, None)
        elif argument.startswith("-C"):
            directory = argument[2:]
        if directory:
            working_directory = (working_directory / directory).absolute()
    options_with_value = {"-o", "--origin", "-b", "--branch", "-u", "--upload-pack",
                          "--template", "--reference", "--reference-if-able",
                          "--separate-git-dir", "-c", "--config", "-j", "--jobs",
                          "--depth", "--shallow-since", "--shallow-exclude",
                          "--filter", "--server-option", "--revision", "--bundle-uri"}
    positional = []
    skip_value = False
    literal = False
    for argument in arguments[arguments.index("clone") + 1:]:
        if skip_value:
            skip_value = False
        elif literal:
            positional.append(argument)
        elif argument == "--":
            literal = True
        elif argument in options_with_value:
            skip_value = True
        elif not argument.startswith("-"):
            positional.append(argument)
    if len(positional) == 2:
        return (working_directory / positional[1]).absolute()
    if len(positional) == 1 and positional[0].startswith("https://"):
        name = urlsplit(positional[0]).path.rstrip("/").rsplit("/", 1)[-1]
        name = name.removesuffix(".git")
        if name and name not in (".", ".."):
            return (working_directory / name).absolute()
    return None


def network_mode(directory):
    return (directory / "network").read_text().strip()


def toggle_network(directory):
    with (directory / "network.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        value = "direct" if network_mode(directory) == "cn" else "cn"
        temporary = directory / ("network-" + uuid.uuid4().hex)
        temporary.write_text(value)
        temporary.replace(directory / "network")
    print("\r\nNetwork switched to " + value + ". Retrying active downloads.", file=sys.stderr, flush=True)


def command_for(kind, arguments, mode):
    environment = os.environ.copy()
    proxy = environment.get("FEDORA_GITHUB_PROXY", "https://gh-proxy.org").rstrip("/")
    arguments = list(arguments)
    # Remove this installer's inherited Git URL rewrite. The shared state is authoritative.
    count = int(environment.get("GIT_CONFIG_COUNT", "0"))
    settings = []
    for index in range(count):
        key = environment.pop(f"GIT_CONFIG_KEY_{index}", "")
        value = environment.pop(f"GIT_CONFIG_VALUE_{index}", "")
        if (key, value) in (
                (f"url.{proxy}/https://github.com/.insteadOf", "https://github.com/"),
                ("url.https://github.com/.insteadOf", f"{proxy}/https://github.com/")):
            continue
        settings.append((key, value))
    environment["GIT_CONFIG_COUNT"] = str(len(settings))
    for index, (key, value) in enumerate(settings):
        environment[f"GIT_CONFIG_KEY_{index}"] = key
        environment[f"GIT_CONFIG_VALUE_{index}"] = value
    if mode == "cn":
        index = len(settings)
        environment[f"GIT_CONFIG_KEY_{index}"] = f"url.{proxy}/https://github.com/.insteadOf"
        environment[f"GIT_CONFIG_VALUE_{index}"] = "https://github.com/"
        environment["GIT_CONFIG_COUNT"] = str(index + 1)
    else:
        # Older checkouts may have stored the accelerated URL as their origin.
        index = len(settings)
        environment[f"GIT_CONFIG_KEY_{index}"] = "url.https://github.com/.insteadOf"
        environment[f"GIT_CONFIG_VALUE_{index}"] = f"{proxy}/https://github.com/"
        environment["GIT_CONFIG_COUNT"] = str(index + 1)

    authenticated = any("authorization:" in arg.lower() or arg in
                        ("--user", "-u", "--oauth2-bearer") for arg in arguments)
    for index, argument in enumerate(arguments):
        if argument.startswith(proxy + "/https://"):
            argument = argument[len(proxy) + 1:]
        if mode == "cn" and kind != "git" and not authenticated and argument.startswith((
                "https://github.com/", "https://raw.githubusercontent.com/",
                "https://api.github.com/")):
            argument = proxy + "/" + argument
        arguments[index] = argument
    for index, argument in enumerate(arguments):
        if argument.startswith(("https://dl.google.com/", "https://dl.google.cn/")):
            arguments[index] = argument.replace("https://dl.google.cn/", "https://dl.google.com/")
            if mode == "cn":
                arguments[index] = arguments[index].replace("https://dl.google.com/", "https://dl.google.cn/")
    if kind == "npm":
        registry = "https://registry.npmmirror.com" if mode == "cn" else "https://registry.npmjs.org"
        return ["/usr/bin/npm", *arguments, "--registry=" + registry], environment
    if kind == "pip":
        environment["PIP_INDEX_URL"] = ("https://pypi.tuna.tsinghua.edu.cn/simple" if mode == "cn"
                                        else "https://pypi.org/simple")
        environment.pop("PIP_EXTRA_INDEX_URL", None)
        return ["/usr/bin/python3", "-m", "pip", *arguments], environment
    if kind == "nvim":
        return ["/usr/bin/nvim", *arguments], environment
    if kind == "flatpak":
        return ["/usr/bin/flatpak", *arguments], environment
    if kind in ("dnf", "dnf-apply"):
        base = ("https://mirrors.tuna.tsinghua.edu.cn/fedora" if mode == "cn" else
                "https://download.fedoraproject.org/pub/fedora/linux")
        options = ["--setopt=keepcache=True"]
        for repo, path in (("fedora", "releases/$releasever/Everything/$basearch/os/"),
                           ("updates", "updates/$releasever/Everything/$basearch/")):
            options += [f"--setopt={repo}.baseurl={base}/{path}",
                        f"--setopt={repo}.metalink=", f"--setopt={repo}.mirrorlist="]
        if kind == "dnf-apply":
            arguments = [argument for argument in arguments if argument != "--refresh"]
        return ["/usr/bin/sudo", "-n", "/usr/bin/dnf", *options,
                *arguments, "--cacheonly" if kind == "dnf-apply" else "--downloadonly"], environment
    return [f"/usr/bin/{kind}", *arguments], environment


@contextlib.contextmanager
def keyboard(enabled):
    descriptor = None
    original = None
    try:
        if enabled:
            try:
                descriptor = os.open("/dev/tty", os.O_RDWR | os.O_NOCTTY)
                original = termios.tcgetattr(descriptor)
                tty.setcbreak(descriptor)
            except OSError:
                if descriptor is not None:
                    os.close(descriptor)
                descriptor = None
        yield descriptor
    finally:
        if descriptor is not None:
            termios.tcsetattr(descriptor, termios.TCSADRAIN, original)
            os.close(descriptor)


def stop_download(process, privileged):
    if process.poll() is not None:
        return
    # DNF is only launched in --downloadonly mode here.
    if privileged:
        subprocess.run(["/usr/bin/sudo", "-n", "/usr/bin/kill", "-TERM", "--",
                        f"-{process.pid}"], check=False, stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL)
    else:
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            process.wait()
            return
    try:
        process.wait(timeout=8)
    except subprocess.TimeoutExpired:
        if privileged:
            subprocess.run(["/usr/bin/sudo", "-n", "/usr/bin/kill", "-KILL", "--",
                            f"-{process.pid}"], check=False)
        else:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        process.wait()


def run_download(directory, kind, arguments):
    job = directory / ("job-" + uuid.uuid4().hex)
    event = job.with_suffix(".event")
    clone_target = None
    if kind == "git":
        candidate = clone_destination(arguments)
    else:
        candidate = None
    if candidate is not None:
        if not candidate.is_symlink() and (not candidate.exists() or (
                candidate.is_dir() and not any(candidate.iterdir()))):
            clone_target = candidate
    label = download_label(kind, arguments)
    job.write_text(json.dumps({"label": label, "pid": os.getpid(),
                               "start": process_start(os.getpid())}))
    process = None
    try:
        with keyboard(os.environ.get("FEDORA_CONTROL_RELAY") != "1") as descriptor:
            print("\n[q] skip current download   [s] switch CN/direct and retry", file=sys.stderr, flush=True)
            while True:
                mode = network_mode(directory)
                command, environment = command_for(kind, arguments, mode)
                print("Network " + mode + " | " + kind, file=sys.stderr, flush=True)
                # sudo's timestamp is associated with the controlling terminal.
                # A separate process group retains that terminal for DNF downloads.
                isolation = {"process_group": 0} if kind == "dnf" else {"start_new_session": True}
                process = subprocess.Popen(command, env=environment, stdin=subprocess.DEVNULL,
                                           **isolation)
                action = ""
                sudo_refreshed = time.monotonic()
                while process.poll() is None:
                    if kind == "dnf" and time.monotonic() - sudo_refreshed >= 30:
                        subprocess.run(["/usr/bin/sudo", "-n", "-v"], check=False,
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        sudo_refreshed = time.monotonic()
                    if event.exists():
                        action = event.read_text().strip()
                        event.unlink(missing_ok=True)
                    if descriptor is not None and select.select([descriptor], [], [], 0.1)[0]:
                        key = os.read(descriptor, 1).lower()
                        if key == b"q":
                            action = "skip"
                        elif key == b"s":
                            toggle_network(directory)
                    elif descriptor is None:
                        time.sleep(0.1)
                    if action == "skip" or network_mode(directory) != mode:
                        stop_download(process, kind == "dnf")
                        if clone_target is not None and clone_target.is_dir():
                            shutil.rmtree(clone_target)
                        break
                if action == "skip":
                    with (directory / "results.tsv").open("a") as stream:
                        stream.write("skipped-download\t" + label + "\n")
                    return 125
                if network_mode(directory) != mode:
                    continue
                return process.returncode
    finally:
        if process is not None and process.poll() is None:
            stop_download(process, kind == "dnf")
        job.unlink(missing_ok=True)
        event.unlink(missing_ok=True)


def relay(directory, arguments):
    """Give the upstream TUI its own PTY, intercepting controls only during downloads."""
    master, slave = pty.openpty()
    with keyboard(True) as descriptor:
        if descriptor is None:
            os.close(master)
            os.close(slave)
            return subprocess.call(arguments)
        fcntl.ioctl(slave, termios.TIOCSWINSZ,
                    fcntl.ioctl(descriptor, termios.TIOCGWINSZ, b"\0" * 8))
        environment = os.environ.copy()
        environment["FEDORA_CONTROL_RELAY"] = "1"
        def establish_terminal():
            os.setsid()
            fcntl.ioctl(0, termios.TIOCSCTTY, 0)

        # A new PTY has its own sudo timestamp. Authenticate before starting downloads.
        command = ["/usr/bin/bash", "-c", 'sudo -v || exit $?; exec "$@"', "controls", *arguments]
        process = subprocess.Popen(command, stdin=slave, stdout=slave, stderr=slave,
                                   env=environment, preexec_fn=establish_terminal)
        os.close(slave)
        try:
            while process.poll() is None:
                ready, _, _ = select.select([descriptor, master], [], [], 0.1)
                if master in ready:
                    try:
                        output = os.read(master, 65536)
                    except OSError:
                        break
                    if output:
                        os.write(descriptor, output)
                if descriptor in ready:
                    data = os.read(descriptor, 1024)
                    jobs = []
                    for path in directory.glob("job-*"):
                        if not path.suffix and path.is_file():
                            jobs.append(path)
                    if jobs and data.lower() == b"q":
                        event = jobs[0].with_suffix(".event")
                        pending = jobs[0].with_suffix(".tmp")
                        pending.write_text("skip")
                        pending.replace(event)
                    elif jobs and data.lower() == b"s":
                        toggle_network(directory)
                    else:
                        os.write(master, data)
            return process.wait()
        finally:
            for path in directory.glob("job-*"):
                if path.suffix:
                    continue
                try:
                    job = json.loads(path.read_text())
                    if job.get("start") and process_start(job["pid"]) == job["start"]:
                        os.kill(job["pid"], signal.SIGTERM)
                except (OSError, ValueError, KeyError):
                    pass
            os.close(master)
            # The upstream process owns package transactions. Let its exit handler finish.
            if process.poll() is None:
                process.send_signal(signal.SIGTERM)
                process.wait()


if __name__ == "__main__":
    def terminated(signum, frame):
        raise SystemExit(128 + signum)

    signal.signal(signal.SIGTERM, terminated)
    state = Path(os.environ["FEDORA_CONTROL_STATE"])
    if sys.argv[1] == "dnf-apply":
        command, environment = command_for("dnf-apply", sys.argv[2:], network_mode(state))
        result = subprocess.call(command, env=environment)
    elif sys.argv[1] == "relay":
        result = relay(state, sys.argv[2:])
    else:
        result = run_download(state, sys.argv[1], sys.argv[2:])
    sys.exit(result if result >= 0 else 128 - result)
