#!/usr/bin/env bash
# CI checks for dot jj trim, against a local "server" (a bare repo) whose default branch is
# develop, with 200 other branches. In a jj repo: n changes nothing; y keeps trunk and your
# bookmarks and deletes the rest; git fetch and jj git fetch don't bring them back; fetching
# and pushing your branches still work, a new one included; a branch fetched by name is
# dropped by the next trim; a rerun with nothing to do says so. In a plain git repo whose
# server calls trunk main: trunk is main. Needs jj (dot install).
set -euo pipefail
repo="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
dot="$repo/bin/dot"

# Each CI step is a fresh shell, so load Homebrew the way dot install finds it.
for prefix in /opt/homebrew /usr/local /home/linuxbrew/.linuxbrew; do
  if [[ -x "$prefix/bin/brew" ]]; then eval "$("$prefix/bin/brew" shellenv)"; break; fi
done
jj --version
# Commits in the test repos only; nothing is written to any git or jj config.
export GIT_AUTHOR_NAME=ci GIT_AUTHOR_EMAIL=ci@example.com GIT_COMMITTER_NAME=ci GIT_COMMITTER_EMAIL=ci@example.com
export JJ_USER=ci JJ_EMAIL=ci@example.com
tmp=$(mktemp -d)
fail() { echo "✗ $*" >&2; exit 1; }
# jj bookmarks as name, name@remote (+ when tracked), leaving out the @git copies.
bookmarks() {
  (cd "$1" && shift && jj bookmark list --all-remotes -T 'name ++ if(remote, "@" ++ remote) ++ if(tracked, "+") ++ "\n"' "$@") |
    grep -v '@git' | tr '\n' ' '
}
remote_refs() { git -C "$1" for-each-ref --format='%(refname:lstrip=3)' refs/remotes/origin | LC_ALL=C sort | tr '\n' ' '; }
# A server repo with trunk $2 and branches feat-1..200, mine and feat/other.
server() {
  git init -q -b "$2" "$tmp/seed-$2"
  git -C "$tmp/seed-$2" commit -q --allow-empty -m base
  local i
  for i in $(seq 1 200); do echo "create refs/heads/feat-$i HEAD"; done |
    git -C "$tmp/seed-$2" update-ref --stdin
  git -C "$tmp/seed-$2" branch mine
  git -C "$tmp/seed-$2" branch feat/other
  git clone -q --bare "$tmp/seed-$2" "$1"
}
# Push a new commit to branch $1 on the server, as someone else.
push_other() {
  git clone -q "$tmp/server.git" "$tmp/other-$1"
  git -C "$tmp/other-$1" checkout -q "$1"
  git -C "$tmp/other-$1" commit -q --allow-empty -m "other $1"
  git -C "$tmp/other-$1" push -q origin "$1"
}

echo '--- A jj repo whose server calls trunk develop'
server "$tmp/server.git" develop
git clone -q "$tmp/server.git" "$tmp/work"
work="$tmp/work"
git -C "$work" remote set-head origin -d # so trim has to ask the server
(cd "$work" && "$dot" jj init </dev/null)
(cd "$work" && jj bookmark track mine --remote origin && jj bookmark create wip -r @-) >/dev/null 2>&1
before=$(remote_refs "$work")
[[ $(wc -w <<<"$before") -eq 203 ]] || fail "test setup: want 203 copies, have $(wc -w <<<"$before")"

if (cd "$work" && echo n | "$dot" jj trim); then fail 'went ahead on n'; fi
[[ "$(remote_refs "$work")" == "HEAD $before" ]] || fail 'n deleted copies'
[[ "$(git -C "$work" config --get-all remote.origin.fetch)" == '+refs/heads/*:refs/remotes/origin/*' ]] ||
  fail 'n changed the fetch refspec'
echo '✓ n changes nothing'

out=$(cd "$work" && echo y | "$dot" jj trim)
grep -q 'Trunk is develop' <<<"$out" || fail "trunk is not develop: $out"
[[ "$(remote_refs "$work")" == 'HEAD develop mine ' ]] || fail "copies left: $(remote_refs "$work")"
[[ "$(git -C "$work" config --get-all remote.origin.fetch)" == '+refs/heads/develop:refs/remotes/origin/develop' ]] ||
  fail "fetch refspec: $(git -C "$work" config --get-all remote.origin.fetch)"
names=$(bookmarks "$work")
[[ "$names" == 'develop develop@origin mine mine@origin+ wip ' ]] ||
  fail "jj bookmarks after trim: $names"
echo '✓ y keeps develop, mine (tracked, still in sync) and wip; deletes the other 201 copies'

push_other develop
push_other feat-1
(cd "$work" && git fetch -q && jj git fetch)
[[ "$(remote_refs "$work")" == 'HEAD develop mine ' ]] || fail "fetch brought copies back: $(remote_refs "$work")"
[[ "$(git -C "$work" log -1 --format=%s origin/develop)" == 'other develop' ]] || fail 'fetch missed develop'
echo '✓ git fetch and jj git fetch bring develop only'

push_other mine
(cd "$work" && jj git fetch --tracked)
[[ "$(cd "$work" && jj log --no-graph -r mine -T description)" == 'other mine' ]] || fail 'jj git fetch --tracked missed mine'
(cd "$work" && jj new mine -m 'my change' && jj bookmark set mine -r @ && jj git push -b mine) >/dev/null 2>&1 ||
  fail 'jj git push -b mine failed'
[[ "$(git -C "$tmp/server.git" log -1 --format=%s mine)" == 'my change' ]] || fail 'the server did not get mine'
(cd "$work" && jj new wip -m 'wip change' && jj bookmark set wip -r @ && jj git push -b wip) >/dev/null 2>&1 ||
  fail 'jj git push -b wip (a new branch) failed'
[[ "$(git -C "$tmp/server.git" log -1 --format=%s wip)" == 'wip change' ]] || fail 'the server did not get wip'
names=$(bookmarks "$work" mine wip)
[[ "$names" == 'mine mine@origin+ wip wip@origin+ ' ]] || fail "after pushes: $names"
[[ -z "$(cd "$work" && jj log --no-graph -r 'mine | wip' -T 'if(conflict, "conflict")')" ]] || fail 'pushes left a conflict'
echo '✓ jj git fetch --tracked and jj git push still work for your branches, a new one too'

(cd "$work" && jj git fetch -b feat-3)
[[ "$(remote_refs "$work")" == 'HEAD develop feat-3 mine wip ' ]] || fail "jj git fetch -b feat-3: $(remote_refs "$work")"
(cd "$work" && echo y | "$dot" jj trim) >/dev/null
[[ "$(remote_refs "$work")" == 'HEAD develop mine wip ' ]] || fail "rerun kept: $(remote_refs "$work")"
out=$(cd "$work" && "$dot" jj trim </dev/null)
grep -q 'Nothing to trim' <<<"$out" || fail "a rerun with nothing to do said: $out"
echo '✓ a branch fetched by name goes on the next trim; a rerun with nothing to do says so'

echo '--- A plain git repo whose server calls trunk main'
server "$tmp/server-main.git" main
git clone -q "$tmp/server-main.git" "$tmp/plain"
git -C "$tmp/plain" checkout -q mine
out=$(cd "$tmp/plain" && echo y | "$dot" jj trim)
grep -q 'Trunk is main' <<<"$out" || fail "trunk is not main: $out"
[[ "$(remote_refs "$tmp/plain")" == 'HEAD main mine ' ]] || fail "plain repo kept: $(remote_refs "$tmp/plain")"
[[ ! -e "$tmp/plain/.jj" ]] || fail 'made a jj repo'
echo '✓ plain git: trunk is main; keeps main and the checked-out branch'

rm -rf "$tmp"
