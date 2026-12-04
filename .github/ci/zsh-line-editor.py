#!/usr/bin/env python3
"""CI check for interactive zsh after dot install, in a real terminal (a pseudo-terminal).

zsh-autosuggestions (fetching suggestions asynchronously) and zsh-syntax-highlighting are loaded,
and typing stays fast: each key shows up within --max-ms on average. Atuin records commands and
feeds the suggestions, and Ctrl-R and the up arrow open Atuin. Starship and zoxide are loaded.
Runs on every CI job, since dot sets up zsh whatever the login shell is. Prints the per-key times
either way.
"""

import argparse
import re
import time

from pty_term import Term, fail, time_typing


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--max-ms", type=float, default=20.0, help="fail above this mean per key")
    ap.add_argument("--measure-only", action="store_true", help="print the times, check nothing")
    ap.add_argument("--shell", default="zsh")
    args = ap.parse_args()

    t = Term([args.shell, "-i"])
    try:
        t.run("echo ready-$((6*7))", "ready-42", timeout=60)

        # Warm up once (first keys can load completion or caches), then time 60 keys.
        mean = time_typing(t, "zsh")
        if args.measure_only:
            return
        if mean > args.max_ms:
            fail(f"typing averages {mean:.1f} ms a key, over {args.max_ms:.0f} ms")

        # Plugins and hooks. ${+name} is 1 when it is set.
        t.run('print -r -- "st"ate as=${+functions[_zsh_autosuggest_start]} '
              'async=${+ZSH_AUTOSUGGEST_USE_ASYNC} strategy=${(j:,:)ZSH_AUTOSUGGEST_STRATEGY} '
              'hl=${+functions[_zsh_highlight]} atuin=${+functions[_atuin_precmd]} '
              'starship=${+functions[prompt_starship_precmd]} zoxide=${+functions[__zoxide_z]}; '
              'echo state-$((1+1))', "state-2")
        state = re.search(rb"state (as=.*)\n", t.text())
        if not state:
            fail("no state line")
        line = state.group(1).decode()
        print(f"zsh: {line}")
        got = dict(kv.split("=", 1) for kv in line.split())
        for key, what in [("as", "zsh-autosuggestions"), ("async", "asynchronous suggestions"),
                          ("hl", "zsh-syntax-highlighting"), ("atuin", "Atuin"),
                          ("starship", "Starship"), ("zoxide", "zoxide")]:
            if got.get(key) != "1":
                fail(f"{what} is not loaded")
        if "atuin" not in got.get("strategy", "").split(","):
            fail(f"suggestions don't come from Atuin: {got.get('strategy')}")

        # Atuin records a command run here.
        t.run("echo hist-$((3+4))-mark", "hist-7-mark")
        for _ in range(10):
            t.run("atuin search --cmd-only --limit 5 'hist-$((3+4))-mark'; echo search-$((4+4))", "search-8")
            if re.search(rb"(^|\n)echo hist-\$\(\(3\+4\)\)-mark\n", t.text()):
                break
            time.sleep(1)
        else:
            fail("Atuin did not record a command run in zsh")
        print("Atuin recorded a command.")

        # Typing the start of that command suggests the rest, from Atuin's history.
        t.quiet()
        t.clear()
        t.send(b"echo hist-$((3")
        t.until(re.escape(b"+4))-mark"), 10, "a suggestion")
        t.send(b"\x15")
        print("Typing suggested the rest of a recorded command.")
        t.run("echo after-suggest-$((4+5))", "after-suggest-9")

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

        # The up arrow opens Atuin too. Esc closes it.
        t.quiet()
        t.clear()
        t.send(b"\x1b[A")
        t.until(rb"\x1b\[\?1049h|\x1b\[6n", 20, "up arrow")
        t.quiet()
        t.send(b"\x1b")
        t.quiet(gap=0.5)
        print("The up arrow opened Atuin.")
        t.send(b"\x15")
        t.run("echo after-up-$((6+6))", "after-up-12")
        print("zsh types fast, with suggestions, highlighting, Atuin, Starship and zoxide.")
    finally:
        t.close()


if __name__ == "__main__":
    main()
