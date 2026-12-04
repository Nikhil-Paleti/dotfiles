#!/usr/bin/env python3
"""CI check for interactive bash after dot install, in a real terminal (a pseudo-terminal).

bash edits the command line with its own readline, not ble.sh, so typing is fast: each key
shows up within --max-ms on average. Atuin still records commands (through the bash-preexec
copy that `atuin init bash` loads), and Ctrl-R and the up arrow open Atuin. Starship and zoxide
are loaded. Prints the per-key times either way.
"""

import argparse
import fcntl
import os
import pty
import re
import select
import signal
import statistics
import struct
import sys
import termios
import time

ROWS, COLS = 40, 120


def fail(msg):
    print(f"✗ {msg}", file=sys.stderr)
    sys.exit(1)


class Term:
    def __init__(self, argv):
        pid, fd = pty.fork()
        if pid == 0:
            fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", ROWS, COLS, 0, 0))
            os.environ["TERM"] = "xterm-256color"
            os.execvp(argv[0], argv)
        self.pid, self.fd = pid, fd
        self.out = b""  # everything read since the last clear()

    def answer_queries(self, chunk):
        # Answer what a terminal would, so full-screen and inline programs don't wait on us.
        for _ in re.finditer(rb"\x1b\[6n", chunk):
            os.write(self.fd, b"\x1b[1;1R")
        if re.search(rb"\x1b\[0?c", chunk):
            os.write(self.fd, b"\x1b[?62;c")
        if re.search(rb"\x1b\[>0?c", chunk):
            os.write(self.fd, b"\x1b[>0;0;0c")

    def read(self, timeout):
        r, _, _ = select.select([self.fd], [], [], timeout)
        if not r:
            return b""
        try:
            chunk = os.read(self.fd, 65536)
        except OSError:
            fail("bash exited")
        self.answer_queries(chunk)
        self.out += chunk
        return chunk

    def until(self, pattern, timeout, what):
        end = time.monotonic() + timeout
        while not re.search(pattern, self.out):
            left = end - time.monotonic()
            if left <= 0:
                tail = self.out[-2000:].decode("utf-8", "replace")
                fail(f"{what}: nothing matched {pattern!r} in {timeout}s. Last output:\n{tail}")
            self.read(left)

    def quiet(self, gap=0.15, limit=5.0):
        """Read until the terminal has been quiet for `gap` seconds."""
        end = time.monotonic() + limit
        while time.monotonic() < end and self.read(gap):
            pass

    def text(self):
        """Output since clear(), without terminal escape sequences and carriage returns."""
        plain = re.sub(rb"\x1b(\[[0-9;?>=]*[ -/]*[@-~]|\][^\x07]*\x07|[()][0-9A-Za-z]|[=>])", b"", self.out)
        return plain.replace(b"\r", b"")

    def clear(self):
        self.out = b""

    def send(self, data):
        os.write(self.fd, data)

    def run(self, command, marker, timeout=30):
        """Run a command line; wait for the line `marker` in its output."""
        self.quiet()
        self.clear()
        self.send(command.encode() + b"\r")
        self.until(re.escape(marker.encode()) + rb"\r?\n", timeout, command)

    def close(self):
        os.kill(self.pid, signal.SIGKILL)
        os.waitpid(self.pid, 0)


def type_and_time(t, text):
    """Type text one key at a time; return each key's time until bash echoes it, in ms."""
    times = []
    for ch in text:
        t.quiet(gap=0.05)
        t.clear()
        start = time.perf_counter()
        t.send(ch.encode())
        end = start + 5
        while ch.encode() not in t.out:
            left = end - time.perf_counter()
            if left <= 0:
                fail(f"the key {ch!r} never showed up")
            t.read(left)
        times.append((time.perf_counter() - start) * 1000)
    return times


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--max-ms", type=float, default=20.0, help="fail above this mean per key")
    ap.add_argument("--measure-only", action="store_true", help="print the times, check nothing")
    ap.add_argument("--shell", default="bash")
    args = ap.parse_args()

    t = Term([args.shell, "-i"])
    try:
        t.run("echo ready-$((6*7))", "ready-42", timeout=60)

        # Warm up once (first keys can load completion or caches), then time 60 keys.
        text = "echo typing-check-the-quick-brown-fox-jumps-over-the-lazy-dog"
        type_and_time(t, "echo warm")
        t.send(b"\x15")  # Ctrl-U: clear the line
        times = type_and_time(t, text)
        t.send(b"\x15")
        mean, p50 = statistics.mean(times), statistics.median(times)
        p95 = sorted(times)[int(len(times) * 0.95) - 1]
        print(f"Typing in bash, {len(times)} keys: mean {mean:.1f} ms, median {p50:.1f} ms, "
              f"95th percentile {p95:.1f} ms, max {max(times):.1f} ms")
        if args.measure_only:
            return

        if mean > args.max_ms:
            fail(f"typing averages {mean:.1f} ms a key, over {args.max_ms:.0f} ms")

        # Line editor and hooks: readline (no ble.sh), Atuin on bash-preexec, Starship, zoxide.
        t.run('printf "%s ble=%s backend=%s starship=%s zoxide=%s\\n" st"ate" "${BLE_VERSION:-none}" '
              '"${ATUIN_PREEXEC_BACKEND:-unset}" "$(declare -F starship_precmd >/dev/null && echo yes)" '
              '"$(declare -F __zoxide_z >/dev/null && echo yes)"; echo state-$((1+1))', "state-2")
        state = re.search(rb"state ble=(\S*) backend=(.*?) starship=(\S*) zoxide=(\S*)\n", t.text())
        if not state:
            fail("no state line")
        ble, backend, starship, zoxide = (s.decode() for s in state.groups())
        print(f"ble.sh: {ble}; Atuin hooks: {backend}; Starship: {starship}; zoxide: {zoxide}")
        if ble != "none":
            fail(f"ble.sh {ble} is loaded")
        if "bash-preexec" not in backend:
            fail(f"Atuin's command hooks are not on bash-preexec: {backend}")
        if starship != "yes" or zoxide != "yes":
            fail("Starship or zoxide is not loaded")

        # Ctrl-R and the up arrow are bound to Atuin (it binds them as readline macros).
        t.run("bind -s | grep -cE '^\"(\\\\C-r|\\\\e\\[A)\": \"\\\\C-x\\\\C-_A'; echo binds-$((2+2))", "binds-4")
        if not re.search(rb"(^|\n)2\n", t.text()):
            fail("Ctrl-R and the up arrow are not both bound to Atuin:\n" + t.out.decode("utf-8", "replace"))

        # Atuin records a command run here.
        t.run("echo hist-$((3+4))-mark", "hist-7-mark")
        for _ in range(10):
            t.run("atuin search --cmd-only --limit 5 'hist-$((3+4))-mark'; echo search-$((4+4))", "search-8")
            if re.search(rb"(^|\n)echo hist-\$\(\(3\+4\)\)-mark\n", t.text()):
                break
            time.sleep(1)
        else:
            fail("Atuin did not record a command run in bash")
        print("Atuin recorded a command.")

        # Ctrl-R opens Atuin's search (full screen); Esc closes it and the prompt still works.
        t.quiet()
        t.clear()
        t.send(b"\x12")
        t.until(rb"\x1b\[\?1049h", 20, "Ctrl-R")
        t.quiet()
        t.send(b"\x1b")
        t.until(rb"\x1b\[\?1049l", 20, "Esc out of Atuin's search")
        print("Ctrl-R opened Atuin's search.")
        t.run("echo after-ctrl-r-$((5+5))", "after-ctrl-r-10")

        # The up arrow opens Atuin's panel under the prompt, which asks where the cursor is (plain
        # readline never does). Esc closes it.
        t.quiet()
        t.clear()
        t.send(b"\x1b[A")
        t.until(rb"\x1b\[6n", 20, "up arrow")
        t.quiet()
        t.send(b"\x1b")
        t.quiet(gap=0.5)
        print("The up arrow opened Atuin.")
        t.send(b"\x15")
        t.run("echo after-up-$((6+6))", "after-up-12")
        print("bash types fast, with Atuin, Starship and zoxide.")
    finally:
        t.close()


if __name__ == "__main__":
    main()
