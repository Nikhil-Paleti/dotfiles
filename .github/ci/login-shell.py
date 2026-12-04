#!/usr/bin/env python3
"""CI check for dot install's login shell step (scripts/install/login-shell.sh). It never changes
the login shell here: off a terminal it doesn't ask; on a terminal (a pseudo-terminal) a no keeps
the shell and is remembered, so the next run doesn't ask. Where zsh is already the login shell
(macOS), it says so. The yes path runs chsh, which needs a password CI doesn't have.
"""

import os
import pty
import pwd
import re
import select
import subprocess
import sys
import time

repo = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
dot = [os.path.join(repo, "bin", "dot"), "install", "zsh"]
declined = os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")),
                        "dotfiles", "login-shell-declined")


def fail(msg, out=""):
    print(out)
    print(f"✗ {msg}", file=sys.stderr)
    sys.exit(1)


def login_shell():
    return pwd.getpwuid(os.getuid()).pw_shell


def on_terminal(answer):
    """Run dot install zsh in a pseudo-terminal; type ANSWER at a [y/N] question. Its output."""
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp("bash", ["bash"] + dot)
    out, end, asked = b"", time.monotonic() + 600, False
    while time.monotonic() < end:
        r, _, _ = select.select([fd], [], [], 1)
        if not r:
            continue
        try:
            chunk = os.read(fd, 65536)
        except OSError:
            break
        if not chunk:
            break
        out += chunk
        if not asked and out.rstrip().endswith(b"[y/N]"):
            asked = True
            os.write(fd, answer.encode() + b"\r")
    os.waitpid(pid, 0)
    return re.sub(rb"\x1b\[[0-9;?]*[A-Za-z]", b"", out).decode("utf-8", "replace").replace("\r", ""), asked


def main():
    before = login_shell()
    print(f"Login shell: {before}")
    off = subprocess.run(["bash"] + dot, stdin=subprocess.DEVNULL, capture_output=True, text=True)
    out = off.stdout + off.stderr
    if off.returncode:
        fail("dot install zsh failed off a terminal", out)
    if os.path.basename(before) == "zsh":
        if not re.search(r"^✓ Login shell \(", out, re.M):
            fail("dot install did not say zsh is already the login shell", out)
        print("zsh is already the login shell, and dot install says so.")
        return
    if "– Login shell skipped (not a terminal" not in out:
        fail("dot install did not skip the login shell question off a terminal", out)
    print("Off a terminal, dot install didn't ask.")

    if os.path.exists(declined):
        os.remove(declined)
    out, asked = on_terminal("n")
    if not asked:
        fail("dot install did not ask on a terminal", out)
    if "Login shell skipped (kept " not in out or not os.path.exists(declined):
        fail("a no was not kept and remembered", out)
    print("On a terminal it asked; a no kept the shell and was remembered.")

    out, asked = on_terminal("y")
    if asked or "you said no before" not in out:
        fail("dot install asked again after a no", out)
    print("The next run didn't ask again.")
    os.remove(declined)
    if login_shell() != before:
        fail(f"the login shell changed to {login_shell()}")
    print(f"The login shell is still {before}.")


if __name__ == "__main__":
    main()
