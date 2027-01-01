#!/usr/bin/env python3
"""Runs update commands in a terminal, hidden at first, and tells the shell how it goes.

Usage: run.py folder command...

It sits between the terminal and the commands, and writes folder/state.json several times per second:
what is running, how far it is, and whether a command waits for an answer, so the shell can tell the user.
"""

import fcntl
import json
import os
import pty
import re
import select
import shutil
import signal
import subprocess
import sys
import termios
import threading
import time
import tty

ASSETS = os.path.dirname(os.path.abspath(__file__))
TICK = 0.2  # seconds
SUDO_REFRESH = 60  # seconds, less than the time sudo remembers the password

# The user already said yes to these by clicking "Update". Any other question is left to them, and so are the new
# permissions of a Flatpak application.
EXPECTED = re.compile(r"Proceed with (the )?(installation|these changes to the \w+ installation)\? \[Y/n\]:? *$")
PERMISSIONS = re.compile(r"permissions:")
# The end of a line that waits for an answer, such as "[Y/n]", "(y/N)", "password for me:", "==>" or "Press Enter".
QUESTION = re.compile(
    r"(\[[YyNn][^\]]*\]:?|\([^()]*\b[Yy]\b[^()]*\):?|[:?>]|\(END\)|\b[Pp]ress .*([Kk]ey|[Ee]nter|ENTER|RETURN).*) *$"
)
HEADER = "\x1b[1m==> "  # before each command
ESCAPES = re.compile(r"\x1b(\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(\x07|\x1b\\)?|[@-Z\\^_=>]|\([A-Z0-9])")
DOWNLOAD = re.compile(r"Total +\( *\d+/\d+\).*?(\d+)%")  # pacman
STEP = re.compile(r"\( *(\d+)/(\d+)\) (?:installing|upgrading|reinstalling|downgrading|removing) (\S+)")  # pacman
FLATPAK = re.compile(r"(?:Installing|Updating) (\d+)/(\d+)…")
TO_REVIEW = re.compile(r"(/\S+\.(?:pacnew|pacsave|new))\b")  # configuration files that were not replaced


def keep_sudo(sudo, asked):
    """Makes sudo remember the password until the end, once it has asked for it: building a package can take longer."""
    while True:
        time.sleep(SUDO_REFRESH)
        if os.path.exists(asked):
            subprocess.run(
                [sudo, "-n", "-v"],
                check=False,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )


def run_all(commands, results):
    """Runs the commands in order, in the same session, so sudo asks for the password once."""
    stopped = []
    signal.signal(signal.SIGINT, lambda *_: stopped.append(True))
    for command in commands:
        if stopped:  # Ctrl-C cancels the next commands too
            break
        os.write(results, json.dumps(["run", command]).encode() + b"\n")
        print(f"{HEADER}{command}\x1b[0m", flush=True)
        # A cancelled command can still say that it succeeded, as the review of caelestia update does.
        if subprocess.run(["sh", "-c", command], check=False, close_fds=True).returncode or stopped:
            os.write(results, json.dumps(["failed", command]).encode() + b"\n")
        print(flush=True)


class Runner:
    def __init__(self, folder, commands):
        self.folder = folder
        self.state = {"pid": os.getpid(), "status": "running", "command": commands[0], "failed": [], "review": []}
        self.raw = b""  # the end of the output
        self.line = ""  # the unfinished line, to look for files to review
        self.full_screen = False  # in a pager or an editor
        self.last_output = time.monotonic()
        os.makedirs(folder, mode=0o700, exist_ok=True)
        for name in ("ask", "asked", "password"):  # left by a killed run
            if os.path.lexists(os.path.join(folder, name)):
                os.remove(os.path.join(folder, name))
        self.save()

        sudo = shutil.which("sudo")  # not the one of this folder
        os.environ["UPDATES_LC_ALL"] = os.environ.get("LC_ALL", "")  # for bin/qs
        os.environ["LC_ALL"] = "C.UTF-8"  # to recognise the output
        os.environ["PATH"] = f"{ASSETS}/bin:{os.environ['PATH']}"  # its sudo asks for the password in the shell
        os.environ["SUDO_ASKPASS"] = f"{ASSETS}/bin/askpass"
        os.environ["UPDATES_DIR"] = folder
        self.results, results = os.pipe()
        self.child, self.terminal = pty.fork()
        if not self.child:
            if sudo:
                threading.Thread(target=keep_sudo, args=(sudo, os.path.join(folder, "asked")), daemon=True).start()
            run_all(commands, results)
            os._exit(0)
        os.close(results)
        os.set_blocking(self.results, False)

    def save(self, **changes):
        self.state.update(changes, time=time.time())
        path = os.path.join(self.folder, "state.json")
        with open(f"{path}.new", "w", encoding="utf-8") as file:
            json.dump(self.state, file)
        os.replace(f"{path}.new", path)

    def resize(self, *_):
        if sys.stdin.isatty():
            size = fcntl.ioctl(0, termios.TIOCGWINSZ, b"\0" * 8)
            fcntl.ioctl(self.terminal, termios.TIOCSWINSZ, size)

    def closed(self, *_):
        """The window was closed, which also stops the commands."""
        with open(os.path.join(self.folder, "state.json"), encoding="utf-8") as file:
            newer = json.load(file)["pid"] != self.state["pid"]  # started while this one showed its errors
        if not newer:
            self.save(status="closed", waiting=False, ask="")
        os._exit(1)

    def read_output(self):
        try:
            data = os.read(self.terminal, 65536)
        except OSError:  # the commands are finished
            return False
        sys.stdout.buffer.write(data)
        sys.stdout.buffer.flush()
        self.last_output = time.monotonic()
        self.raw = (self.raw + data)[-8192:]
        for switch in re.findall(rb"\x1b\[\?1049([hl])", data):
            self.full_screen = switch == b"h"
        *lines, self.line = (self.line + data.decode(errors="replace")).split("\n")
        self.line = self.line[-8192:]
        for line in lines:
            for path in TO_REVIEW.findall(ESCAPES.sub("", line)):
                if path not in self.state["review"]:
                    self.state["review"].append(path)
        return True

    def read_results(self):
        try:
            data = os.read(self.results, 65536)
        except BlockingIOError:
            return
        for line in data.decode().splitlines():
            kind, command = json.loads(line)
            if kind == "failed":
                self.state["failed"].append(command)
            else:
                self.state["command"] = command

    def ask(self):
        """The request of askpass, if sudo waits for the password."""
        try:
            with open(os.path.join(self.folder, "ask"), encoding="utf-8") as file:
                return file.read().strip()
        except FileNotFoundError:
            return ""

    def update(self):
        self.read_results()
        self.raw = self.raw[max(self.raw.rfind(HEADER.encode()), 0) :]  # without the previous command
        text = self.raw.decode(errors="replace")
        if text.startswith(HEADER):
            text = text.partition("\n")[2]
        text = ESCAPES.sub("", text)
        lines = [line.rstrip("\r").rsplit("\r", 1)[-1] for line in text.split("\n")]
        silence = time.monotonic() - self.last_output
        if silence > TICK and EXPECTED.search(lines[-1]) and not PERMISSIONS.search(text):
            os.write(self.terminal, b"\n")
            self.raw = b""
        ask = self.ask()
        progress = None
        label = next((line.strip() for line in reversed(lines) if line.strip()), "")
        found = max(
            (m for r in (DOWNLOAD, STEP, FLATPAK) for m in r.finditer(text)), key=lambda m: m.start(), default=None
        )
        if found and found.re is DOWNLOAD:
            progress = int(found[1]) / 100
            label = "Downloading"
        elif found:
            progress = int(found[1]) / int(found[2])
            if found.re is STEP:
                label = f"{found[1]}/{found[2]} {found[3]}"
        self.save(
            label=label[:200],
            progress=progress,
            ask=ask,
            waiting=not ask and silence > 2 and bool(self.full_screen or QUESTION.search(lines[-1])),
        )

    def run(self):
        signal.signal(signal.SIGHUP, self.closed)
        signal.signal(signal.SIGTERM, self.closed)
        signal.signal(signal.SIGINT, self.closed)  # at the end: during the commands, Ctrl-C goes to them
        signal.signal(signal.SIGWINCH, self.resize)
        self.resize()
        settings = termios.tcgetattr(0) if sys.stdin.isatty() else None
        if settings:
            tty.setraw(0)
        inputs = [self.terminal, 0]
        next_update = 0
        try:
            while True:
                ready = select.select(inputs, [], [], TICK)[0]
                if 0 in ready:
                    typed = os.read(0, 4096)
                    if typed:
                        os.write(self.terminal, typed)
                    else:
                        inputs.remove(0)
                if self.terminal in ready:
                    if not self.read_output():
                        break
                elif os.waitpid(self.child, os.WNOHANG)[0]:  # something left in the background keeps the terminal open
                    self.child = 0
                    break
                if time.monotonic() >= next_update:
                    self.update()
                    next_update = time.monotonic() + TICK
        finally:
            if settings:
                termios.tcsetattr(0, termios.TCSADRAIN, settings)
        if self.child:
            os.waitpid(self.child, 0)
        self.read_results()
        if self.state["failed"]:
            self.save(status="failed", waiting=False, ask="")
            print("\x1b[1;31mThese commands failed:\x1b[0m", *self.state["failed"], sep="\n  ")
            print("Press Enter to close this window...", end="", flush=True)
            sys.stdin.readline()
            self.closed()
        else:
            self.save(status="done", waiting=False, ask="")


if __name__ == "__main__":
    Runner(sys.argv[1], sys.argv[2:]).run()
