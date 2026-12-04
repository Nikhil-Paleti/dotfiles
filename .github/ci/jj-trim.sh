#!/usr/bin/env bash
# CI checks for dot jj trim, against a local "server" (a bare repo) whose default branch is
# develop, with 200 other branches. In a jj repo: n changes nothing; y keeps trunk and your
# bookmarks and deletes the rest, then packs refs; git fetch and jj git fetch don't bring them back; fetching
# and pushing your branches still work, a new one included; a branch fetched by name is
# dropped by the next trim; a rerun with nothing to do says so. In a plain git repo whose
# server calls trunk main: trunk is main. Tags, against a server with tags (one only on a
# deleted release branch): n changes nothing; y writes a backup, deletes the local copies of
# origin's tags but keeps tags of your own, stops jj tracking origin's copies (so jj git push
# --deleted can't delete them on the server), hides the release-only commits, and jj git fetch
# brings no tags back; the printed undo puts everything back as it was; a rerun does nothing;
# tags already deleted by hand only get untracked. In a fresh git clone jj never fetched into
# (so jj has no record of origin's tags): trim reads origin's tags with git ls-remote and deletes
# only copies that match by name and commit, and if the server can't be read it deletes no tag.
# In every tags case the server's files are byte-identical before and after. Needs jj 0.44+.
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
# Every file of a server repo and its bytes, as one hash: any write to the server changes it.
server_state() {
  (cd "$1" && { find . -type f | LC_ALL=C sort; find . -type f -print0 | LC_ALL=C sort -z | xargs -0 cat; } |
    git hash-object --stdin)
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

packed=$(cat "$work/.git/packed-refs" 2>/dev/null || true)
if (cd "$work" && echo n | "$dot" jj trim); then fail 'went ahead on n'; fi
[[ "$(remote_refs "$work")" == "HEAD $before" ]] || fail 'n deleted copies'
[[ "$(cat "$work/.git/packed-refs" 2>/dev/null || true)" == "$packed" ]] || fail 'n packed refs'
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
# Symbolic refs like origin/HEAD always stay as files.
loose=$(find "$work/.git/refs" -type f -exec grep -L '^ref: ' {} +)
[[ -z "$loose" ]] || fail "refs left unpacked: $loose"
echo '✓ y packs the refs into .git/packed-refs'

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

echo '--- Tags'
git init -q -b main "$tmp/seed-tags"
(
  cd "$tmp/seed-tags"
  for i in 1 2 3; do git commit -q --allow-empty -m "main $i"; done
  git tag -a v1 -m v1 HEAD~1
  git tag light HEAD~2
  git checkout -q -b release HEAD~1
  git commit -q --allow-empty -m 'release only'
  git tag -a rel-1 -m rel-1 HEAD
  git checkout -q main
)
git clone -q --bare "$tmp/seed-tags" "$tmp/server-tags.git"
git -C "$tmp/server-tags.git" branch -q -D release
# Everything about tags, as jj and git see them.
tag_state() {
  (cd "$1" && jj tag list --all-remotes -T 'name ++ if(remote, "@" ++ remote) ++ if(tracked, "+") ++ " "' &&
    git for-each-ref --format='%(refname) %(objectname)' refs/tags | tr '\n' ' ')
}
released() { (cd "$1" && jj log --no-graph -r 'description(substring:"release only")' -T '"seen"'); }
# jj git push --dry-run with nothing to push: jj up to 0.47 says "Nothing changed."; 0.48 lists no
# "Changes to push" and only says "Dry-run requested, not pushing." (an error says neither).
pushes_nothing() {
  grep -qE 'Nothing changed|Dry-run requested' <<<"$1" && ! grep -qiE 'changes to push|delete' <<<"$1"
}
git clone -q "$tmp/server-tags.git" "$tmp/tags"
t="$tmp/tags"
(cd "$t" && "$dot" jj init </dev/null && jj git fetch) >/dev/null 2>&1
git -C "$t" tag mine HEAD
(cd "$t" && jj git import) >/dev/null 2>&1
before=$(tag_state "$t")
[[ "$before" == *'rel-1@origin+'* && "$(released "$t")" == seen ]] || fail "test setup: $before"

if (cd "$t" && echo n | "$dot" jj trim); then fail 'went ahead on n'; fi
[[ "$(tag_state "$t")" == "$before" ]] || fail 'n changed tags'
echo '✓ n changes no tags'

served=$(server_state "$tmp/server-tags.git")
out=$(cd "$t" && echo y | "$dot" jj trim)
[[ "$(server_state "$tmp/server-tags.git")" == "$served" ]] || fail 'trim changed the server'
grep -q "copies of 3 of origin's tags" <<<"$out" || fail "prompt: $out"
grep -q 'hides commits' <<<"$out" || fail "prompt does not say commits get hidden: $out"
[[ "$(git -C "$t" tag)" == mine ]] || fail "tags left: $(git -C "$t" tag | tr '\n' ' ')"
names=$(cd "$t" && jj tag list --all-remotes -T 'name ++ if(remote, "@" ++ remote) ++ if(tracked, "+") ++ " "')
[[ "$names" == 'light@origin mine mine@git+ rel-1@origin v1@origin ' ]] || fail "jj tags after trim: $names"
[[ -z "$(released "$t")" ]] || fail 'the release-only commit still shows'
push=$(cd "$t" && jj git push --deleted --dry-run 2>&1)
pushes_nothing "$push" || fail "a push would delete tags on the server: $push"
backup=$(sed -n "s/.*(backup: \(.*\.refs\))$/\1/p" <<<"$out")
[[ -f "$backup" && $(wc -l < "$backup") -eq 3 ]] || fail "backup: $backup"
[[ "$(git -C "$tmp/server-tags.git" tag | tr '\n' ' ')" == 'light rel-1 v1 ' ]] || fail 'the server lost tags'
echo '✓ y keeps your own tag, deletes the 3 copies after a backup, hides the release-only commit'
echo '✓ jj no longer tracks them, so jj git push --deleted has nothing to delete'

git -C "$tmp/seed-tags" tag v2 HEAD
git -C "$tmp/seed-tags" push -q "$tmp/server-tags.git" v2
(cd "$t" && git fetch -q && jj git fetch) >/dev/null 2>&1
[[ "$(git -C "$t" tag)" == mine ]] || fail "a fetch brought tags: $(git -C "$t" tag | tr '\n' ' ')"
out2=$(cd "$t" && "$dot" jj trim </dev/null)
grep -q 'Nothing to trim' <<<"$out2" || fail "a rerun with nothing to do said: $out2"
echo '✓ jj git fetch brings no tags; a rerun has nothing to do'

undo=$(sed -n '/To undo the tag step/,/For one tag/p' <<<"$out" | sed -n 's/^  //p')
[[ $(wc -l <<<"$undo") -eq 4 ]] || fail "undo: $undo"
(cd "$t" && while IFS= read -r line; do bash -c "$line"; done <<<"$undo") >/dev/null 2>&1
[[ "$(tag_state "$t")" == "$before" ]] || fail "undo: $(tag_state "$t") want $before"
[[ "$(released "$t")" == seen ]] || fail 'undo: the release-only commit is still hidden'
echo '✓ the printed undo puts every tag, its tracking and the release-only commit back'

git clone -q "$tmp/server-tags.git" "$tmp/byhand"
(cd "$tmp/byhand" && "$dot" jj init </dev/null && jj git fetch && jj tag delete 'glob:*') >/dev/null 2>&1
push=$(cd "$tmp/byhand" && jj git push --deleted --dry-run 2>&1)
grep -q 'delete' <<<"$push" || fail "test setup: tags deleted by hand should be pending deletion: $push"
out=$(cd "$tmp/byhand" && echo y | "$dot" jj trim)
grep -q "jj stops tracking 4 of origin's tags" <<<"$out" || fail "by hand: $out"
push=$(cd "$tmp/byhand" && jj git push --deleted --dry-run 2>&1)
pushes_nothing "$push" || fail "by hand: a push would still delete tags: $push"
echo '✓ tags deleted by hand: trim stops jj tracking them, so no push deletes them on the server'

echo '--- Tags in a fresh git clone that jj has never fetched into'
# The server has light, rel-1, v1 and v2. Here: light moved to another commit, plus mine.
git clone -q "$tmp/server-tags.git" "$tmp/fresh"
f="$tmp/fresh"
(cd "$f" && "$dot" jj init </dev/null) >/dev/null 2>&1
git -C "$f" tag -f light HEAD >/dev/null
git -C "$f" tag mine HEAD
(cd "$f" && jj git import) >/dev/null 2>&1
[[ "$(tag_state "$f")" != *@origin* ]] || fail "test setup: jj already has origin's tags: $(tag_state "$f")"
before=$(tag_state "$f")
served=$(server_state "$tmp/server-tags.git")

if (cd "$f" && echo n | "$dot" jj trim); then fail 'went ahead on n'; fi
[[ "$(tag_state "$f")" == "$before" ]] || fail 'n changed tags'
[[ -z "$(git -C "$f" config --get remote.origin.tagOpt || true)" ]] || fail 'n set tagOpt'
echo '✓ n changes no tags'

out=$(cd "$f" && echo y | "$dot" jj trim)
[[ "$(server_state "$tmp/server-tags.git")" == "$served" ]] || fail 'trim changed the server'
grep -q "copies of 3 of origin's tags (checked against origin just now)" <<<"$out" || fail "prompt: $out"
[[ "$(git -C "$f" tag | tr '\n' ' ')" == 'light mine ' ]] || fail "tags left: $(git -C "$f" tag | tr '\n' ' ')"
[[ "$(git -C "$f" rev-parse 'light^{commit}')" == "$(git -C "$f" rev-parse HEAD)" ]] || fail 'light moved'
[[ "$(cd "$f" && jj config get remotes.origin.fetch-tags)" == '~*' ]] || fail 'jj fetch-tags not set'
[[ "$(git -C "$f" config --get remote.origin.tagOpt)" == '--no-tags' ]] || fail 'git tagOpt not set'
push=$(cd "$f" && jj git push --deleted --dry-run 2>&1)
pushes_nothing "$push" || fail "a push would delete tags on the server: $push"
[[ "$(git -C "$tmp/server-tags.git" tag | tr '\n' ' ')" == 'light rel-1 v1 v2 ' ]] || fail 'the server lost tags'
echo '✓ y deletes the 3 copies that match the server; keeps light (another commit) and mine'
echo "✓ the server's files are byte-identical, and jj git push --deleted has nothing to delete"

(cd "$f" && git fetch -q && jj git fetch) >/dev/null 2>&1
[[ "$(git -C "$f" tag | tr '\n' ' ')" == 'light mine ' ]] || fail "a fetch brought tags: $(git -C "$f" tag | tr '\n' ' ')"
[[ "$(tag_state "$f")" != *@origin* ]] || fail "jj git fetch recorded origin's tags: $(tag_state "$f")"
out2=$(cd "$f" && "$dot" jj trim </dev/null)
grep -q 'Nothing to trim' <<<"$out2" || fail "a rerun with nothing to do said: $out2"
[[ "$(server_state "$tmp/server-tags.git")" == "$served" ]] || fail 'the rerun changed the server'
echo '✓ git fetch and jj git fetch bring no tags; a rerun has nothing to do'

undo=$(sed -n '/To undo the tag step/,/For one tag/p' <<<"$out" | sed -n 's/^  //p')
[[ $(wc -l <<<"$undo") -eq 3 ]] || fail "undo: $undo"
(cd "$f" && while IFS= read -r line; do bash -c "$line"; done <<<"$undo") >/dev/null 2>&1
[[ "$(tag_state "$f")" == "$before" ]] || fail "undo: $(tag_state "$f") want $before"
[[ -z "$(git -C "$f" config --get remote.origin.tagOpt || true)" ]] || fail 'undo left tagOpt'
echo '✓ the printed undo puts every tag and setting back'

git clone -q "$tmp/server-tags.git" "$tmp/offline"
(cd "$tmp/offline" && "$dot" jj init </dev/null) >/dev/null 2>&1
git -C "$tmp/offline" remote set-url origin "$tmp/no-such-server.git"
before=$(git -C "$tmp/offline" for-each-ref --format='%(refname) %(objectname)' refs/tags)
out=$(cd "$tmp/offline" && echo y | "$dot" jj trim 2>&1)
grep -q "couldn't read origin's tags, so no tag copies are deleted" <<<"$out" || fail "offline: $out"
[[ "$(git -C "$tmp/offline" for-each-ref --format='%(refname) %(objectname)' refs/tags)" == "$before" ]] ||
  fail 'offline: tags were deleted'
[[ "$(git -C "$tmp/offline" config --get remote.origin.tagOpt)" == '--no-tags' ]] || fail 'offline: tagOpt not set'
echo "✓ when origin can't be read, no tag is deleted; fetches still stop bringing tags"

rm -rf "$tmp"
