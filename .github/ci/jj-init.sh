#!/usr/bin/env bash
# CI checks for dot jj init, in throwaway repos: a plain repo becomes colocated jj; a rerun says
# it already is; in an LFS repo it refuses while an LFS file has edits, changes nothing on no,
# and on yes turns LFS files into pointers that jj sees as unchanged, which git lfs brings back.
# Needs jj (dot install) and git-lfs. The LFS repo needs no server: committing stores the
# content in .git/lfs.
set -euo pipefail
repo="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
dot="$repo/bin/dot"

# Each CI step is a fresh shell, so load Homebrew the way dot install finds it.
for prefix in /opt/homebrew /usr/local /home/linuxbrew/.linuxbrew; do
  if [[ -x "$prefix/bin/brew" ]]; then eval "$("$prefix/bin/brew" shellenv)"; break; fi
done
jj --version
git lfs version
# Commits in the test repos only; nothing is written to any git or jj config.
export GIT_AUTHOR_NAME=ci GIT_AUTHOR_EMAIL=ci@example.com GIT_COMMITTER_NAME=ci GIT_COMMITTER_EMAIL=ci@example.com
export JJ_USER=ci JJ_EMAIL=ci@example.com
tmp=$(mktemp -d)
fail() { echo "✗ $*" >&2; exit 1; }

echo '--- A plain git repo'
git init -q "$tmp/plain"
mkdir "$tmp/plain/src"
echo hello > "$tmp/plain/src/a.txt"
git -C "$tmp/plain" add -A && git -C "$tmp/plain" commit -qm init
(cd "$tmp/plain/src" && "$dot" jj init </dev/null) # from a subfolder, with no prompt
[[ -d "$tmp/plain/.jj" ]] || fail 'no .jj after dot jj init'
(cd "$tmp/plain" && jj status >/dev/null) || fail 'jj status failed in the new repo'
out=$(cd "$tmp/plain" && "$dot" jj init </dev/null)
grep -q 'Already a jj repo' <<<"$out" || fail "rerun said: $out"
echo '✓ plain repo is colocated jj; a rerun says it already is'

echo '--- An LFS repo with downloaded content'
lfs="$tmp/lfs"
git init -q "$lfs"
git -C "$lfs" lfs install --local >/dev/null
git -C "$lfs" lfs track '*.bin' >/dev/null
head -c 4096 /dev/urandom > "$lfs/model.bin"
cp "$lfs/model.bin" "$tmp/model.orig"
echo notes > "$lfs/notes.txt"
git -C "$lfs" add -A && git -C "$lfs" commit -qm init
git -C "$lfs" lfs ls-files | grep -q ' \* model.bin$' || fail 'test setup: model.bin is not downloaded content'

# An LFS file with edits: refuses, changes nothing.
echo edit >> "$lfs/model.bin"
if (cd "$lfs" && "$dot" jj init </dev/null); then fail 'went ahead with an edited LFS file'; fi
[[ ! -e "$lfs/.jj" ]] || fail 'made .jj despite an edited LFS file'
git -C "$lfs" checkout -q -- model.bin
echo '✓ refuses while an LFS file has edits'

# Answer no: changes nothing.
if (cd "$lfs" && echo n | "$dot" jj init); then fail 'went ahead on n'; fi
[[ ! -e "$lfs/.jj" ]] || fail 'made .jj on n'
cmp -s "$lfs/model.bin" "$tmp/model.orig" || fail 'model.bin changed on n'
echo '✓ n changes nothing'

# Answer yes, with an edit to a normal file that must survive.
echo more >> "$lfs/notes.txt"
(cd "$lfs" && echo y | "$dot" jj init)
[[ -d "$lfs/.jj" ]] || fail 'no .jj after yes'
head -n 1 "$lfs/model.bin" | grep -q '^version https://git-lfs' || fail 'model.bin is not a pointer'
git -C "$lfs" lfs ls-files | grep -q ' - model.bin$' || fail 'git lfs ls-files does not show a pointer'
grep -q more "$lfs/notes.txt" || fail 'the edit to notes.txt was lost'
changed=$(cd "$lfs" && jj diff --name-only)
[[ "$changed" == notes.txt ]] || fail "jj sees these as changed (want only notes.txt): $changed"
echo '✓ y turns LFS files into pointers; jj sees only the real edit'

# The content comes back from .git/lfs.
git -C "$lfs" lfs checkout model.bin >/dev/null
cmp -s "$lfs/model.bin" "$tmp/model.orig" || fail 'git lfs checkout did not bring model.bin back'
echo '✓ git lfs brings the content back'

rm -rf "$tmp"
