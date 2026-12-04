"""A real terminal (a pseudo-terminal) for CI's interactive shell checks: bash-line-editor.py and
zsh-line-editor.py. Start a shell in it, type into it, read what it draws, time each key.
"""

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
WATCHDOG_S = 200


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
        # A shell that stops to wait for input would hang the check until CI's step timeout,
        # with nothing printed. Fail sooner, with what it drew last.
        signal.signal(signal.SIGALRM, self._timed_out)
        signal.alarm(WATCHDOG_S)

    def _timed_out(self, *_):
        tail = self.out[-2000:].decode("utf-8", "replace")
        fail(f"the check took over {WATCHDOG_S}s; the shell may be waiting for input. Last output:\n{tail}")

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
            fail("the shell exited")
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
        # On macOS a process that exits waits until its terminal output is read; closing our end
        # of the terminal ends that wait, so waitpid returns.
        os.close(self.fd)
        os.waitpid(self.pid, 0)
        signal.alarm(0)


def type_and_time(t, text):
    """Type text one key at a time; return each key's time until the shell echoes it, in ms."""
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


def time_typing(t, shell):
    """Warm up, then time 60 keys and print the times; return the mean in ms."""
    text = "echo typing-check-the-quick-brown-fox-jumps-over-the-lazy-dog"
    type_and_time(t, "echo warm")
    t.send(b"\x15")  # Ctrl-U: clear the line
    times = type_and_time(t, text)
    t.send(b"\x15")
    mean, p50 = statistics.mean(times), statistics.median(times)
    p95 = sorted(times)[int(len(times) * 0.95) - 1]
    print(f"Typing in {shell}, {len(times)} keys: mean {mean:.1f} ms, median {p50:.1f} ms, "
          f"95th percentile {p95:.1f} ms, max {max(times):.1f} ms")
    return mean
