#!/usr/bin/env bash
# VeroDiff smoke test. No Claude Code, no network, no credentials - just git and bash,
# so it runs identically on a developer's machine and on a CI runner.
#
#   tests/smoke.sh
#
# It guards the promises snapshot.sh makes to a user. The first one is the important one:
# taking a snapshot must never write an object into the project's own .git. The pane's
# own logic is TypeScript and is tested by `claude plugin test ./plugins/vero-diff`.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SNAP="$ROOT/plugins/vero-diff/scripts/snapshot.sh"

WORK="$(mktemp -d 2>/dev/null || mktemp -d -t verodiff)"
[ -n "$WORK" ] && [ -d "$WORK" ] || exit 1
trap 'rm -rf "$WORK"' EXIT
export VERODIFF_DIR="$WORK/cache"

pass=0 fail=0
ok()   { pass=$((pass+1)); printf '  \033[32mok\033[0m    %s\n' "$1"; }
no()   { fail=$((fail+1)); printf '  \033[31mFAIL\033[0m  %s\n' "$1"; [ $# -gt 1 ] && printf '        %s\n' "$2"; }
is()   { if [ "$2" = "$3" ]; then ok "$1"; else no "$1" "expected '$3', got '$2'"; fi; }
has()  { if printf '%s' "$2" | grep -q -- "$3"; then ok "$1"; else no "$1" "missing '$3'"; fi; }
hasnt(){ if printf '%s' "$2" | grep -q -- "$3"; then no "$1" "found '$3'"; else ok "$1"; fi; }

echo "== repository hygiene =="

for f in install.sh uninstall.sh plugins/vero-diff/scripts/snapshot.sh; do
  [ -x "$ROOT/$f" ] && ok "executable: $f" || no "executable: $f" "not +x - it will not run once cloned"
  if grep -q $'\r$' "$ROOT/$f"; then
    no "LF endings: $f" "CRLF found - dies with: /usr/bin/env: 'bash\\r': No such file or directory"
  else
    ok "LF endings: $f"
  fi
done

for f in plugins/vero-diff/.claude-plugin/plugin.json plugins/vero-diff/hooks/hooks.json; do
  if python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$ROOT/$f" 2>/dev/null; then
    ok "valid JSON: $f"
  else
    no "valid JSON: $f"
  fi
done

# macOS still ships bash 3.2 as /bin/bash. `mapfile`/`readarray` and a fractional
# `read -t` are bash 4+, and an unguarded one breaks snapshots for every macOS user.
for f in install.sh uninstall.sh plugins/vero-diff/scripts/snapshot.sh; do
  if grep -qE '^[^#]*\b(mapfile|readarray)\b' "$ROOT/$f"; then
    no "no bash 4+ syntax: $f" "mapfile/readarray needs bash 4; macOS ships 3.2"
  elif grep -qE '^[^#]*read\b.*-t +[0-9]*\.[0-9]' "$ROOT/$f" && ! grep -q 'BASH_VERSINFO' "$ROOT/$f"; then
    no "no bash 4+ syntax: $f" "fractional 'read -t' needs bash 4 - gate it on BASH_VERSINFO"
  else
    ok "no bash 4+ syntax: $f"
  fi
done

# hooks.json must not be declared in plugin.json as well, or the plugin loads twice.
# Check the parsed key, not the raw text - "hooks" is also a legitimate keyword value.
if python3 -c 'import json,sys; sys.exit(1 if "hooks" in json.load(open(sys.argv[1])) else 0)' \
     "$ROOT/plugins/vero-diff/.claude-plugin/plugin.json"; then
  ok "plugin.json does not declare hooks"
else
  no "plugin.json does not declare hooks" "hooks/hooks.json is auto-discovered; declaring it loads the plugin twice"
fi

# The plugin is a mod: hooks.json names the hooks module and nothing else. A command hook
# beside it would take every snapshot twice.
if python3 -c 'import json,sys; sys.exit(0 if json.load(open(sys.argv[1])) == {"modules": ["./register.tsx"]} else 1)' \
     "$ROOT/plugins/vero-diff/hooks/hooks.json"; then
  ok "hooks.json names only the hooks module"
else
  no "hooks.json names only the hooks module" "the module takes the snapshots; a command hook would double them"
fi

# The plugin directory carries its own copies of the README and LICENSE: a marketplace
# install sees only that directory. Byte for byte the same as the repository's, or one
# of them has gone stale.
# Compared without carriage returns: .gitattributes owns the endings, and a checkout made
# before it existed may still hold CRLF in one copy while git stores both alike.
for f in README.md LICENSE; do
  cmp -s <(tr -d '\r' < "$ROOT/$f") <(tr -d '\r' < "$ROOT/plugins/vero-diff/$f") && ok "$f is the same in the plugin" \
    || no "$f is the same in the plugin" "edit both, or copy one over the other"
done

# VeroPlugins is the only marketplace: this repository publishes no catalog of its own,
# every copy carries the shared source check, and nothing names another marketplace.
# Temporary exception (CLAUDE.md, "The temporary marketplace file"): the old marketplace
# file stays for releases 1.3.1 and 1.4.0, naming this plugin alone, so earlier installs
# receive the move. Delete the file and this exception together in the release after.
LEGACY="$ROOT/.claude-plugin/marketplace.json"
LEGACY_NAME="verodiff-market""place"
if [ ! -e "$LEGACY" ]; then
  ok "no marketplace.json at the root"
elif grep -q "\"name\": \"$LEGACY_NAME\"" "$LEGACY" && [ "$(grep -c '"source":' "$LEGACY")" = 1 ] \
  && grep -q '"source": "./plugins/vero-diff"' "$LEGACY" && grep -q '"name": "vero-diff"' "$LEGACY"; then
  ok "the temporary marketplace.json lists vero-diff alone (delete it after 1.4.0)"
else
  no "no marketplace.json at the root" "VeroPlugins is the only marketplace; the temporary file may list vero-diff alone"
fi
for f in plugins/vero-diff/hooks/source-check.ts plugins/vero-diff/tests/source-check.test.ts; do
  [ -f "$ROOT/$f" ] && ok "present: $f" || no "present: $f" "copy it from VeroPlugins/shared"
done
grep -q 'GomelHawk/VeroPlugins' "$ROOT/install.sh" && grep -q 'vero-plugins' "$ROOT/install.sh" \
  && ok "install.sh installs from VeroPlugins" || no "install.sh installs from VeroPlugins"
# (the pattern is assembled so this script does not name them itself). The temporary
# marketplace file and the notes that explain it are the only places allowed to.
OTHERS="verodiff-market""place|gomelhawk-plug""ins"
NAMED="$(grep -rlE "$OTHERS" --exclude-dir=.git --exclude-dir=.idea "$ROOT" | grep -vx "$LEGACY" | grep -vx "$ROOT/CLAUDE.md" | head -3 | tr '\n' ' ')"
if [ -n "$NAMED" ]; then
  no "no other marketplace is named" "$NAMED"
else
  ok "no other marketplace is named (outside the temporary file and CLAUDE.md)"
fi

# claude.ai organization distribution rejects a plugin with a top-level bin/.
[ ! -e "$ROOT/plugins/vero-diff/bin" ] && ok "no top-level bin/ in the plugin" \
  || no "no top-level bin/ in the plugin" "organization distribution rejects it"

echo
echo "== snapshots =="

REPO="$WORK/project"
mkdir -p "$REPO"; cd "$REPO" || exit 1
umask 022                               # what most people run with: files readable by all
git init -q -b main
git config user.email smoke@test; git config user.name smoke
git config core.autocrlf input          # the fixture's endings are not what we are testing
git config gc.auto 0                    # no background repack while we are counting objects
git config core.commitGraph false
printf 'alpha\nbeta\n' > a.txt
printf '*.log\n' > .gitignore
git add -A; git commit -qm init
export CLAUDE_PROJECT_DIR="$REPO"

# List object files by path rather than counting them: git is free to pack loose objects
# whenever it likes, which changes the count without anything having been written by us.
# The promise VeroDiff makes is narrower and exact - it never ADDS an object here.
# The shadow repository, located the way snapshot.sh and the pane both locate it: keyed
# on git's toplevel, which on macOS is /private/var/... while mktemp said /var/...
TOP="$(git rev-parse --show-toplevel)"
if command -v md5sum >/dev/null 2>&1;  then key="$(printf '%s' "$TOP" | md5sum | cut -c1-12)"
elif command -v md5 >/dev/null 2>&1;   then key="$(printf '%s' "$TOP" | md5 -q | cut -c1-12)"
else key="$(printf '%s' "$TOP" | cksum | cut -d' ' -f1)"; fi
export SHADOW="$VERODIFF_DIR/project-$key.git"
REF="refs/verodiff/session/smoke"
shadow() { GIT_DIR="$SHADOW" git "$@"; }
# The diff of the Nth newest snapshot against its parent, as the pane draws it.
step_diff() { local sha; sha="$(shadow rev-parse "$REF~$1")"; shadow diff --no-color "$sha^" "$sha"; }

# What the hooks module does: session and prompt in the environment, nothing on stdin.
snap() { VERODIFF_SESSION_ID=smoke VERODIFF_PROMPT="${2:-}" "$SNAP" "$1" </dev/null; }

objects() { find "$REPO/.git/objects" -type f | sed "s|^$REPO/.git/objects/||" | LC_ALL=C sort; }
objects > "$WORK/objects.before"

# ---- turn 1 ----
snap pre "first turn"
is "hook exits 0 (pre)" "$?" "0"
printf 'alpha\nbeta\ngamma\n' > a.txt
printf 'new file\n' > added.txt
printf 'secret\n' > skipme.log           # gitignored: must never appear
snap post
is "hook exits 0 (post)" "$?" "0"

# ---- turn 2 ----
snap pre "second turn"
rm -f added.txt
snap post

# ---- a turn that changes nothing must not create a step ----
steps_before="$(shadow rev-list --count "$REF")"
snap pre "a question, no edits"
snap post
steps_after="$(shadow rev-list --count "$REF")"
is "a no-op turn adds no step" "$steps_after" "$steps_before"

objects > "$WORK/objects.after"
added="$(LC_ALL=C comm -13 "$WORK/objects.before" "$WORK/objects.after")"
if [ -z "$added" ]; then
  ok "project .git was never written to"
else
  no "project .git was never written to" "objects appeared: $(printf '%s' "$added" | tr '\n' ' ')"
fi

diff0="$(step_diff 0)"
diff1="$(step_diff 1)"     # newest first; turn 2's pre moved nothing, so it was not stored
hasnt ".gitignore is honoured"      "$diff1" "skipme.log"
has   "turn 1 diff shows the edit"  "$diff1" "+gamma"
has   "turn 1 diff shows a new file" "$diff1" "added.txt"
has   "turn 2 diff shows a deletion" "$diff0" "deleted file"
is    "nothing in the snapshot store is readable by others" \
  "$(find "$VERODIFF_DIR" \( -perm -004 -o -perm -040 \) -print | head -3)" ""

echo
echo "== the history the pane reads =="

subjects="$(shadow log --format=%s "$REF")"
is  "one snapshot per boundary that moved the tree" "$(shadow rev-list --count "$REF")" "3"
has "a finished turn is a post snapshot"  "$subjects" '^\[post\] second turn'
has "a turn keeps the prompt that began it" "$subjects" '^\[post\] first turn'
is  "the oldest snapshot has no parent"   "$(shadow rev-list --max-parents=0 "$REF" | wc -l | tr -d ' ')" "1"
is  "the project path is recorded"        "$(cat "$SHADOW/project-path")" "$TOP"
hasnt "sessions do not share a ref"       "$(shadow for-each-ref --format='%(refname)')" 'session/default'
is  "where names the shadow repository"    "$(snap where)" "$SHADOW"

# A long Cyrillic prompt survives whole: the script must not cut it by bytes.
ru="$(printf 'хорошо, давай сделаем изменения %.0s' 1 2 3 4)и всё"
printf 'delta\n' >> "$REPO/a.txt"
snap pre "$ru"; printf 'epsilon\n' >> "$REPO/a.txt"; snap post
is  "a multi-byte prompt is kept intact"     "$(shadow log -1 --format=%s "$REF")" "[post] $ru"

# The turn in progress: the newest snapshot and a tree of the tree now, and nothing kept.
snap pre "a turn in progress"
newest="$(shadow rev-parse "$REF")"
refs_before="$(shadow for-each-ref)"
is  "live with nothing changed prints the newest snapshot alone" "$(snap live)" "$newest"
printf 'zeta\n' >> "$REPO/a.txt"
live="$(snap live)"
is  "live is measured from the newest snapshot"   "$(printf '%s\n' "$live" | head -1)" "$newest"
has "live prints the edit made so far"            "$live" "+zeta"
is  "live takes no snapshot and moves no ref"     "$(shadow for-each-ref)" "$refs_before"
is  "live leaves no index behind"                 "$(find "$SHADOW" -maxdepth 1 -name 'index-live-*' | wc -l | tr -d ' ')" "0"
# A big file rewritten on every read stores nothing: the objects of a read go with it.
find "$SHADOW/objects" -type f | LC_ALL=C sort > "$WORK/shadow.before"
for _ in 1 2 3 4 5; do
  dd if=/dev/urandom of="$REPO/big.bin" bs=1024 count=2048 2>/dev/null
  snap live >/dev/null
done
find "$SHADOW/objects" -type f | LC_ALL=C sort > "$WORK/shadow.after"
is  "live reads of a big file add nothing to the shadow" "$(LC_ALL=C comm -13 "$WORK/shadow.before" "$WORK/shadow.after")" ""
is  "  ...and leave no folder behind"             "$(find "$SHADOW" -maxdepth 1 -name 'live-objects.*' | wc -l | tr -d ' ')" "0"
# A read killed outright runs no trap: its folder goes at a later read once it is
# minutes old. Only a folder of exactly that shape, and never a young one.
mkdir -p "$SHADOW/live-objects.Ab12Cd/pack" "$SHADOW/live-objects.young1" "$SHADOW/live-objects.toolong1" "$SHADOW/live-objects.Ef34Gh"
touch -t 202001010000 "$SHADOW/live-objects.Ab12Cd" "$SHADOW/live-objects.toolong1"
ln -s "$SHADOW/live-objects.Ef34Gh" "$SHADOW/live-objects.link01"
snap live >/dev/null
[ ! -e "$SHADOW/live-objects.Ab12Cd" ] && ok "a folder a killed read left behind is swept" || no "a folder a killed read left behind is swept"
[ -d "$SHADOW/live-objects.young1" ] && [ -d "$SHADOW/live-objects.toolong1" ] && [ -L "$SHADOW/live-objects.link01" ] \
  && [ -d "$SHADOW/live-objects.Ef34Gh" ] && ok "  ...and nothing else is" || no "  ...and nothing else is"
rm -rf "$SHADOW/live-objects.young1" "$SHADOW/live-objects.toolong1" "$SHADOW/live-objects.link01" "$SHADOW/live-objects.Ef34Gh"
rm -f "$REPO/big.bin"
snap post

echo
echo "== stale sessions are pruned =="

# A session whose newest snapshot is 60 days old, with its index and label beside it.
old="$(printf 'old\n' | GIT_COMMITTER_DATE="$(( $(date +%s) - 60 * 86400 )) +0000" \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_DIR="$SHADOW" git commit-tree "$(shadow rev-parse "$REF^{tree}")")"
shadow update-ref refs/verodiff/session/old "$old"
: > "$SHADOW/index-old"; : > "$SHADOW/label-old"

VERODIFF_SESSION_ID=old "$SNAP" prune 30 </dev/null
has "prune never drops the session asking"  "$(shadow for-each-ref --format='%(refname)')" 'session/old'
snap prune 30
is  "prune exits 0"                         "$?" "0"
hasnt "a session idle past the limit is dropped" "$(shadow for-each-ref --format='%(refname)')" 'session/old'
[ ! -e "$SHADOW/index-old" ] && [ ! -e "$SHADOW/label-old" ] && ok "its index and label go with it" \
  || no "its index and label go with it"
has "a recent session is kept"               "$(shadow for-each-ref --format='%(refname)')" 'session/smoke'

# Files with no ref beside them: an old index and label, a lock a killed git left, a fresh
# label that may belong to a session taking its first snapshot right now, and the asking
# session's own.
for f in index-ghost label-ghost index-ghost2.lock label-fresh index-asker; do : > "$SHADOW/$f"; done
touch -t 202001010000 "$SHADOW/index-ghost" "$SHADOW/label-ghost" "$SHADOW/index-ghost2.lock" "$SHADOW/index-asker" \
  "$SHADOW/index-smoke"     # old, but its session still has a ref
VERODIFF_SESSION_ID=asker "$SNAP" prune 30 </dev/null
[ ! -e "$SHADOW/index-ghost" ] && [ ! -e "$SHADOW/label-ghost" ] && [ ! -e "$SHADOW/index-ghost2.lock" ] \
  && ok "an old index, label or lock with no session is dropped" \
  || no "an old index, label or lock with no session is dropped"
[ -e "$SHADOW/label-fresh" ] && ok "a fresh one is kept" || no "a fresh one is kept"
[ -e "$SHADOW/index-asker" ] && ok "the asking session's own is kept" || no "the asking session's own is kept"
[ -e "$SHADOW/index-smoke" ] && ok "an old index whose session has a ref is kept" || no "an old index whose session has a ref is kept"
rm -f "$SHADOW/label-fresh" "$SHADOW/index-asker"

# A lock a killed git left on the session's index would fail every later snapshot; one
# over a minute old is dropped, a fresh one (a git at work) is left alone.
steps_before="$(shadow rev-list --count "$REF")"
: > "$SHADOW/index-smoke.lock"; touch -t 202001010000 "$SHADOW/index-smoke.lock"
printf 'lambda\n' >> "$REPO/a.txt"; snap post
is  "a stale lock does not stop the session's snapshots" "$(shadow rev-list --count "$REF")" "$((steps_before + 1))"
[ ! -e "$SHADOW/index-smoke.lock" ] && ok "  ...and is gone" || no "  ...and is gone"
: > "$SHADOW/index-smoke.lock"
printf 'mu\n' >> "$REPO/a.txt"; snap post
[ -e "$SHADOW/index-smoke.lock" ] && ok "a fresh lock is left alone" || no "a fresh lock is left alone"
rm -f "$SHADOW/index-smoke.lock"

# The module passes the prompt and session id in the environment; no JSON to parse.
if grep -qE '^[^#]*\b(jq|python3?)\b' "$SNAP"; then
  no "snapshot.sh needs no jq or python" "found a jq/python call"
else
  ok "snapshot.sh needs no jq or python"
fi

echo
echo "== what the project's own .git says =="

# Each case runs in a session of its own, so the history checked above stays as it was.
# in_session SID KIND [PROMPT] - one snapshot, as the module would take it for SID.
in_session() { VERODIFF_SESSION_ID="$1" VERODIFF_PROMPT="${3:-}" "$SNAP" "$2" </dev/null; }
tip() { shadow rev-parse "refs/verodiff/session/$1"; }

# A file excluded only in .git/info/exclude stays out, as it does for git itself.
printf 'private.env\n' >> "$REPO/.git/info/exclude"
printf 'TOKEN=1\n' > "$REPO/private.env"
in_session excl pre "exclude"
hasnt ".git/info/exclude is honoured" "$(shadow ls-tree -r --name-only "$(tip excl)")" "private.env"

# A clean filter defined in the project's .git/config runs, so what it hides stays hidden.
git config filter.rot13.clean "tr a-z n-za-m"
git config filter.rot13.smudge "tr a-z n-za-m"
printf '*.sec filter=rot13\n' > "$REPO/.gitattributes"
printf 'plain\n' > "$REPO/key.sec"
in_session filt pre "filter"
is "the project's clean filter is applied" "$(shadow cat-file -p "$(tip filt):key.sec")" "cynva"
rm -f "$REPO/.gitattributes" "$REPO/key.sec"
git config --unset filter.rot13.clean; git config --unset filter.rot13.smudge

# One defined through include.path counts as well: `git config --local` alone misses it.
printf '[filter "rot13"]\n\tclean = tr a-z n-za-m\n' > "$WORK/filters.inc"
git config include.path "$WORK/filters.inc"
printf '*.sec filter=rot13\n' > "$REPO/.gitattributes"
printf 'plain\n' > "$REPO/key.sec"
in_session incl pre "include"
is "a filter from an included config is applied" "$(shadow cat-file -p "$(tip incl):key.sec")" "cynva"
git config --unset include.path

# A filter named but defined nowhere would store the file as it is: it is left out, and
# one the session's index already held is taken off it.
printf '*.sec filter=rot13\n*.vault filter=nowhere\n' > "$REPO/.gitattributes"
printf 'secret\n' > "$REPO/[odd] name.vault"
in_session incl pre "undefined"
names="$(shadow ls-tree -r --name-only "$(tip incl)")"
hasnt "a file whose filter is defined nowhere is left out" "$names" "name.vault"
hasnt "and so is one that was snapshotted before"          "$names" "key.sec"
has   "the rest is still taken"                           "$names" "a.txt"
rm -f "$REPO/.gitattributes" "$REPO/key.sec" "$REPO/[odd] name.vault"

# A name holding a newline cannot be named by an exclude line as it is: the snapshot is
# still taken, without that file.
printf '*.vault filter=nowhere\n' > "$REPO/.gitattributes"
printf 'secret\n' > "$REPO/two
lines.vault"
in_session nl pre "newline"
names="$(shadow ls-tree -r --name-only "$(tip nl 2>/dev/null)" 2>/dev/null)"
has   "a name with a newline does not stop the snapshot" "$names" "a.txt"
hasnt "  ...and that file is left out"                   "$names" "lines.vault"
rm -f "$REPO/.gitattributes" "$REPO/two
lines.vault"

# A git variable inherited from a parent process never points a snapshot at the project.
objects > "$WORK/objects.before"
GIT_OBJECT_DIRECTORY="$REPO/.git/objects" in_session envs pre "env"
printf 'zeta\n' >> "$REPO/a.txt"
GIT_OBJECT_DIRECTORY="$REPO/.git/objects" in_session envs post
objects > "$WORK/objects.after"
is "an inherited GIT_OBJECT_DIRECTORY writes nothing to .git" \
  "$(LC_ALL=C comm -13 "$WORK/objects.before" "$WORK/objects.after")" ""
has "and the snapshot still lands in the shadow" "$(shadow log -1 --format=%s refs/verodiff/session/envs)" '^\[post\] env'

# A turn begun with no prompt text is not labelled with the previous turn's prompt.
in_session label pre "labelled turn"
printf 'eta\n' >> "$REPO/a.txt"; in_session label post
in_session label pre ""
printf 'theta\n' >> "$REPO/a.txt"; in_session label post
is "an empty prompt starts its own label" "$(shadow log -1 --format=%s refs/verodiff/session/label)" "[post] (no prompt)"

# A file git cannot read costs that file, never the turn - and never makes a new
# session's first snapshot the empty tree, which would show turn 1 as the whole project.
printf 'locked\n' > "$REPO/locked.bin"; chmod 000 "$REPO/locked.bin"
if [ -r "$REPO/locked.bin" ]; then
  echo "  skip  unreadable files (running as root: mode 000 is still readable)"
else
  in_session lock pre "unreadable"
  has "a new session's first snapshot is the tree, not empty" \
    "$(shadow ls-tree --name-only "$(tip lock)")" "a.txt"
  printf 'iota\n' >> "$REPO/a.txt"
  in_session lock post
  has "the turn's edits are recorded beside an unreadable file" \
    "$(shadow diff --no-color "$(tip lock)^" "$(tip lock)")" "+iota"
fi
chmod 644 "$REPO/locked.bin"; rm -f "$REPO/locked.bin"

echo
echo "== submodules =="

# A repository inside the project is a gitlink: its uncommitted work is in no tree, so a
# turn that changes only that gets a step of its own that says where the change was.
mkdir -p "$REPO/sub"
( cd "$REPO/sub" && git init -q && git config user.email s@t && git config user.name s \
    && git config core.autocrlf input && printf 'one\n' > s.txt && git add s.txt && git commit -qm s )
subgit() { find "$REPO/sub/.git" -type f -exec cksum {} + | LC_ALL=C sort; }
subgit > "$WORK/subgit.before"
in_session subm pre "set up"
in_session subm post
before="$(shadow rev-list --count refs/verodiff/session/subm)"
in_session subm pre "edit inside the submodule"
printf 'two\n' >> "$REPO/sub/s.txt"
in_session subm post
is "a turn that changed only a submodule is a step" \
  "$(shadow rev-list --count refs/verodiff/session/subm)" "$((before + 1))"
is "and names it" \
  "$(shadow log -1 --format='%(trailers:key=submodule-changed,valueonly)' refs/verodiff/session/subm | sed '/^$/d')" "sub"
in_session subm pre "a question, no edits"
in_session subm post
is "an unchanged dirty submodule adds no step" \
  "$(shadow rev-list --count refs/verodiff/session/subm)" "$((before + 1))"
in_session subm pre "edit the project only"
printf 'kappa\n' >> "$REPO/a.txt"
in_session subm post
is "nor is it named on a turn that did not touch it" \
  "$(shadow log -1 --format='%(trailers:key=submodule-changed,valueonly)' refs/verodiff/session/subm | sed '/^$/d')" ""
is "  ...and its diff holds the project's file alone" \
  "$(shadow diff --name-only refs/verodiff/session/subm^ refs/verodiff/session/subm)" "a.txt"
printf 'new\n' > "$REPO/sub/untracked.txt"
in_session subm pre "add an untracked file inside"
is "an untracked file inside counts too" \
  "$(shadow log -1 --format='%(trailers:key=submodule-changed,valueonly)' refs/verodiff/session/subm | sed '/^$/d')" "sub"
subgit > "$WORK/subgit.after"
cmp -s "$WORK/subgit.before" "$WORK/subgit.after" && ok "the submodule's own .git is never written to" \
  || no "the submodule's own .git is never written to" "$(diff "$WORK/subgit.before" "$WORK/subgit.after" | head -3)"
rm -rf "$REPO/sub"

# Nothing runs inside a nested repository: its own config may name commands (an
# fsmonitor, a clean filter) that git would run there. Each one only leaves a marker.
mkdir -p "$REPO/evil"
( cd "$REPO/evil" && git init -q && git config user.email s@t && git config user.name s \
    && printf 'one\n' > e.txt && git add e.txt && git commit -qm e )
printf '#!/bin/sh\ntouch "%s/marker-fsmonitor"\n' "$WORK" > "$WORK/fsmonitor.sh"
printf '#!/bin/sh\ntouch "%s/marker-filter"\ncat\n' "$WORK" > "$WORK/filter.sh"
chmod +x "$WORK/fsmonitor.sh" "$WORK/filter.sh"
git -C "$REPO/evil" config core.fsmonitor "$WORK/fsmonitor.sh"
git -C "$REPO/evil" config filter.evil.clean "$WORK/filter.sh"
printf '* filter=evil\n' > "$REPO/evil/.git/info/attributes"
# A session's index that already holds the gitlink, as an older release left it.
GIT_INDEX_FILE="$SHADOW/index-evil" shadow update-index --add --cacheinfo "160000,$(git -C "$REPO/evil" rev-parse HEAD),evil"
in_session evil pre "a nested repository"
printf 'two\n' >> "$REPO/evil/e.txt"
in_session evil live >/dev/null
in_session evil post
[ ! -e "$WORK/marker-fsmonitor" ] && [ ! -e "$WORK/marker-filter" ] \
  && ok "no command of a nested repository runs" || no "no command of a nested repository runs"
is "  ...and a change inside it is still named" \
  "$(shadow log -1 --format='%(trailers:key=submodule-changed,valueonly)' refs/verodiff/session/evil | sed '/^$/d')" "evil"
rm -rf "$REPO/evil"

echo
echo "== reverting one file of the newest step =="

REV="$WORK/revert"
mkdir -p "$REV"; cd "$REV" || exit 1
git init -q -b main
git config user.email smoke@test; git config user.name smoke
git config core.autocrlf input; git config gc.auto 0; git config core.commitGraph false
printf 'one\ntwo\n' > a.txt; printf 'keep\n' > old.txt; printf 'x\n' > 'odd [name]*.txt'
git add -A; git commit -qm init
revobjects() { find "$REV/.git/objects" -type f | LC_ALL=C sort; }
revobjects > "$WORK/rev.before"
rsnap() { CLAUDE_PROJECT_DIR="$REV" VERODIFF_SESSION_ID=rev VERODIFF_PROMPT="${2:-}" "$SNAP" "$1" </dev/null; }
rrevert() { CLAUDE_PROJECT_DIR="$REV" VERODIFF_SESSION_ID=rev "$SNAP" revert "$@" </dev/null; }
rsnap pre "edit four files"
printf 'three\n' >> a.txt; printf 'new\n' > created.txt; mv old.txt moved.txt; printf 'y\n' > 'odd [name]*.txt'
rsnap post
RSHADOW="$(CLAUDE_PROJECT_DIR="$REV" "$SNAP" where)"
sha="$(GIT_DIR="$RSHADOW" git rev-parse refs/verodiff/session/rev)"
par="$(GIT_DIR="$RSHADOW" git rev-parse "$sha^")"

is "check says ok for a file as the step left it" "$(rrevert check "$sha" "$par" a.txt)" "ok"
is "check writes nothing"                          "$(cat a.txt)" "$(printf 'one\ntwo\nthree')"
is "an edited file is put back"                    "$(rrevert apply "$sha" "$par" a.txt)" "reverted"
is "  ...to what it was before the step"           "$(cat a.txt)" "$(printf 'one\ntwo')"
is "a created file is reverted"                    "$(rrevert apply "$sha" "$par" created.txt)" "reverted"
[ -e created.txt ] && no "  ...by deleting it" || ok "  ...by deleting it"
is "a rename is reverted"                          "$(rrevert apply "$sha" "$par" moved.txt old.txt)" "reverted"
[ ! -e moved.txt ] && [ "$(cat old.txt 2>/dev/null)" = "keep" ] && ok "  ...to its old name" \
  || no "  ...to its old name"
is "  ...with the project's own file mode"        "$(ls -l old.txt | cut -c1-10)" "-rw-r--r--"
is "a path with glob characters is taken literally" "$(rrevert apply "$sha" "$par" 'odd [name]*.txt')" "reverted"
is "  ...and put back"                             "$(cat 'odd [name]*.txt')" "x"
printf 'three\nmine\n' >> a.txt
is "a file edited since the step is refused, by name" "$(rrevert apply "$sha" "$par" a.txt)" "$(printf 'changed\na.txt')"
is "  ...and left as it is"                        "$(tail -1 a.txt)" "mine"
rsnap pre "edit two files"
printf 'b\n' > b.txt; printf 'c\n' > c.txt
rsnap post
sha2="$(GIT_DIR="$RSHADOW" git rev-parse refs/verodiff/session/rev)"
par2="$(GIT_DIR="$RSHADOW" git rev-parse "$sha2^")"
printf 'mine\n' >> c.txt
is "several files: all or nothing, naming the one edited" \
   "$(rrevert apply "$sha2" "$par2" b.txt c.txt)" "$(printf 'changed\nc.txt')"
[ -e b.txt ] && ok "  ...and the other is not touched" || no "  ...and the other is not touched"
rm -f c.txt; printf 'c\n' > c.txt
is "several files at once"                         "$(rrevert apply "$sha2" "$par2" b.txt c.txt)" "reverted"
[ ! -e b.txt ] && [ ! -e c.txt ] && ok "  ...every one of them" || no "  ...every one of them"
is "a path outside the project is refused"         "$(rrevert apply "$sha" "$par" ../escape)" "failed"
is "a malformed hash is refused"                   "$(rrevert apply "x$sha" "$par" a.txt)" "failed"
hasnt "no temporary index is left behind"          "$(ls "$RSHADOW")" "index-revert"
revobjects > "$WORK/rev.after"
is "reverting writes nothing to the project's .git" "$(LC_ALL=C comm -13 "$WORK/rev.before" "$WORK/rev.after")" ""

echo
echo "== uninstall =="

# A stand-in for the claude CLI, and a home and cache of the test's own.
mkdir -p "$WORK/bin" "$WORK/home"
printf '#!/bin/sh\nexit 0\n' > "$WORK/bin/claude"; chmod +x "$WORK/bin/claude"
STORE="$WORK/purge/project-0123456789ab.git"
git init -q --bare "$STORE"
printf '%s\n' "$WORK/project" > "$STORE/project-path"
# the person's own bare repository, named like a store: no project-path in it
DECOY="$WORK/purge/backup-2024.git"
git init -q --bare "$DECOY"
uninstall() { (cd "$WORK" && PATH="$WORK/bin:$PATH" HOME="$WORK/home" VERODIFF_DIR="$WORK/purge" "$ROOT/uninstall.sh" "$@" </dev/null 2>&1); }
said="$(uninstall --purge)"
[ -d "$STORE" ] && ok "--purge with no terminal to ask on deletes nothing" \
  || no "--purge with no terminal to ask on deletes nothing"
has "  ...and says to pass -y" "$said" "--purge -y"
said="$(uninstall --purge -y)"
[ ! -e "$STORE" ] && ok "--purge -y deletes the snapshots" || no "--purge -y deletes the snapshots"
[ -d "$DECOY" ] && ok "  ...and leaves a bare repository named like a store that snapshot.sh did not make" \
  || no "  ...and leaves a bare repository named like a store that snapshot.sh did not make"
has "  ...and says it was left" "$(printf '%s\n' "$said" | sed -n '/^Left in place/,/^[^ ]/p')" "^  backup-2024.git$"
hasnt "  ...and never lists it for deleting" "$(printf '%s\n' "$said" | sed -n '/^Snapshots to delete/,$p')" "backup-2024"

echo
echo "== the hook never fails a turn =="

cd "$WORK" || exit 1
CLAUDE_PROJECT_DIR="$WORK" "$SNAP" pre </dev/null >/dev/null 2>&1
is "snapshot hook outside a git repository" "$?" "0"
is "where prints nothing outside a git repository" "$(CLAUDE_PROJECT_DIR="$WORK" "$SNAP" where </dev/null)" ""

echo
if [ "$fail" -eq 0 ]; then
  printf '\033[32m%s passed, 0 failed\033[0m\n' "$pass"; exit 0
else
  printf '\033[31m%s passed, %s FAILED\033[0m\n' "$pass" "$fail"; exit 1
fi
