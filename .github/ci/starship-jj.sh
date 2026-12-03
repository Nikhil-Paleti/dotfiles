#!/usr/bin/env bash
# CI checks for the Starship jj module (config/starship/starship.toml), with a stand-in jj that
# answers like the real one, after a delay: fast jj shows the current change at once; slow jj
# never holds up the prompt, which shows the last run's result instead; runs never overlap.
# The module runs as Starship runs it (its bash, script on stdin), with /bin/bash too, since
# that is bash 3.2 on the Mac. With Starship installed (dot install), also through Starship.
set -euo pipefail
repo="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
toml="$repo/config/starship/starship.toml"
# Each CI step is a fresh shell, so load Homebrew the way dot install finds it.
for prefix in /opt/homebrew /usr/local /home/linuxbrew/.linuxbrew; do
  if [[ -x "$prefix/bin/brew" ]]; then eval "$("$prefix/bin/brew" shellenv)"; break; fi
done
tmp=$(mktemp -d)
fail() { echo "✗ $*" >&2; exit 1; }

# The module's command: the lines between command = ''' and ''' under [custom.jj].
awk '/^\[custom\.jj\]/ { on = 1 } on && /^command = '"'''"'$/ { body = 1; next }
  body && /^'"'''"'$/ { exit } body { print }' "$toml" >"$tmp/command.sh"
[[ -s "$tmp/command.sh" ]] || fail "no [custom.jj] command in $toml"
if command -v shellcheck >/dev/null; then shellcheck -s bash "$tmp/command.sh"; fi

# Stand-in jj: logs each call, sleeps $FAKE_JJ_DELAY seconds, prints a change or a bookmark.
mkdir -p "$tmp/bin" "$tmp/repo/.jj"
cat >"$tmp/bin/jj" <<'EOF'
#!/bin/sh
echo call >>"$FAKE_JJ_LOG"
sleep "$FAKE_JJ_DELAY"
case "$*" in
  *bookmarks*) printf main ;;
  *) printf '%s' "$FAKE_JJ_CHANGE" ;;
esac
EOF
chmod +x "$tmp/bin/jj"
export PATH="$tmp/bin:$PATH" XDG_CACHE_HOME="$tmp/cache" FAKE_JJ_LOG="$tmp/jj.log"

# Milliseconds since the epoch (date +%N is GNU only; perl is on both runners).
now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000'; }
# Starship gives up on a module after 500 ms (command_timeout); the prompt must stay well under.
limit=450
# Runs the module in the test repo with $1 as bash; sets $out and $took (milliseconds).
prompt() {
  local start
  start=$(now_ms)
  out=$(cd "$tmp/repo" && "$1" --noprofile --norc <"$tmp/command.sh")
  took=$(($(now_ms) - start))
}
# Waits for a background run to finish (its lock goes away).
settle() { local n=0; while ls "$XDG_CACHE_HOME"/dotfiles/starship-jj/*.lock >/dev/null 2>&1; do
  ((n++ < 100)) || fail 'a background jj run never finished'; sleep 0.1; done; }

shells=(bash)
if [[ -x /bin/bash && "$(command -v bash)" != /bin/bash ]]; then shells+=(/bin/bash); fi
for sh in "${shells[@]}"; do
  echo "Module under $sh: $("$sh" --version | head -n 1)"
  rm -rf "$XDG_CACHE_HOME" && : >"$FAKE_JJ_LOG"

  export FAKE_JJ_DELAY=0 FAKE_JJ_CHANGE=aaaa
  prompt "$sh"
  [[ $out == 'aaaa on main' ]] || fail "fast jj: prompt showed '$out', want 'aaaa on main'"
  echo "  ✓ fast jj: the prompt shows the current change (${took} ms)"

  export FAKE_JJ_DELAY=3 FAKE_JJ_CHANGE=bbbb
  prompt "$sh"
  ((took < limit)) || fail "slow jj: the prompt took ${took} ms"
  [[ $out == 'aaaa on main' ]] || fail "slow jj: prompt showed '$out', want the last run's 'aaaa on main'"
  echo "  ✓ slow jj: the prompt does not wait (${took} ms) and shows the last result"

  calls=$(wc -l <"$FAKE_JJ_LOG")
  prompt "$sh"
  [[ $(wc -l <"$FAKE_JJ_LOG") == "$calls" ]] || fail 'slow jj: a second run started while one was running'
  echo '  ✓ slow jj: a new prompt starts no second run while one is running'

  settle
  export FAKE_JJ_DELAY=0
  prompt "$sh"
  [[ $out == 'bbbb on main' ]] || fail "after the slow run: prompt showed '$out', want 'bbbb on main'"
  echo '  ✓ the next prompt shows what the slow run found'
done

# Through Starship itself: its timeout warning must not appear, and the module must render.
if command -v starship >/dev/null; then
  echo "Through $(starship --version | head -n 1):"
  rm -rf "$XDG_CACHE_HOME"
  export STARSHIP_CONFIG="$toml" STARSHIP_CACHE="$tmp/starship-cache" FAKE_JJ_DELAY=0 FAKE_JJ_CHANGE=cccc
  # Shows what Starship logged when a check fails.
  starship_fail() { cat "$tmp/starship.err" >&2; fail "$@"; }
  rendered=$(cd "$tmp/repo" && starship module custom.jj 2>"$tmp/starship.err")
  [[ $rendered == *'cccc on main'* ]] || starship_fail "Starship showed '$rendered', want 'cccc on main'"
  echo '  ✓ fast jj: Starship shows the current change'
  export FAKE_JJ_DELAY=3 FAKE_JJ_CHANGE=dddd
  start=$(now_ms)
  rendered=$(cd "$tmp/repo" && starship module custom.jj 2>>"$tmp/starship.err")
  took=$(($(now_ms) - start))
  if grep -i 'timed out' "$tmp/starship.err" >/dev/null; then starship_fail "Starship timed out running the module (${took} ms)"; fi
  [[ $rendered == *'cccc on main'* ]] || starship_fail "slow jj: Starship showed '$rendered' after ${took} ms, want 'cccc on main'"
  ((took < limit)) || starship_fail "slow jj: Starship took ${took} ms"
  echo "  ✓ slow jj: Starship does not wait (${took} ms) or time out, and shows the last result"
  settle
fi
rm -rf "$tmp"
echo 'Starship jj module checks passed.'
