#!/usr/bin/env bash
# The one place that knows where VeroDiff's snapshots live and how they are taken.
# The plugin's hooks module runs it; it never writes a single object into the project's
# own .git, and always exits 0 so it can never get in the way of a turn.
#
#   snapshot.sh pre          snapshot the working tree as a turn starts
#   snapshot.sh post         snapshot it as the turn ends
#   snapshot.sh live         print the session's newest snapshot, then the diff from it to
#                            the working tree now, for the turn in progress; keeps nothing
#   snapshot.sh where        print the shadow repository's path, take nothing
#   snapshot.sh prune DAYS   drop sessions whose newest snapshot is older than DAYS
#   snapshot.sh revert check|apply SHA PARENT PATH [OLD_PATH]
#                            put one file back as it was in PARENT, provided it is still
#                            as SHA left it; prints ok (check), reverted, failed, or
#                            changed and then the paths edited since, one per line
#
# Input comes from the environment, so no JSON parser is needed:
#   VERODIFF_SESSION_ID   the session's id (its ref, index and label are its own)
#   VERODIFF_PROMPT       the prompt that started the turn, for a `pre` snapshot
#   CLAUDE_PROJECT_DIR    the project; the current directory when unset
#   VERODIFF_DIR          where snapshots live; ~/.cache/verodiff when unset
set -uo pipefail

# Snapshots hold the person's files and prompts: only they may read them. A revert puts
# the project's own umask back before it writes a file into the project.
PROJECT_UMASK="$(umask)"
umask 077

# A git variable inherited from whoever started Claude Code (a git hook, a wrapper) would
# point these commands somewhere else - GIT_OBJECT_DIRECTORY even into the project's own
# .git. Start from none of them; GIT_DIR and the rest are set below on purpose.
for var in $(git rev-parse --local-env-vars 2>/dev/null); do unset "$var"; done

KIND="${1:-snap}"

cd "${CLAUDE_PROJECT_DIR:-$PWD}" 2>/dev/null || exit 0
TOP="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$TOP" || exit 0

# --- where snapshots live --------------------------------------------------
CACHE="${VERODIFF_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/verodiff}"
if command -v md5sum >/dev/null 2>&1;  then key="$(printf '%s' "$TOP" | md5sum | cut -c1-12)"
elif command -v md5 >/dev/null 2>&1;   then key="$(printf '%s' "$TOP" | md5 -q | cut -c1-12)"
else key="$(printf '%s' "$TOP" | cksum | cut -d' ' -f1)"; fi
SHADOW="$CACHE/$(basename "$TOP")-$key.git"

# The module hands this path to git and to rm: in Git Bash it is spelt the way Windows
# programs read it too (C:/Users/...).
if [ "$KIND" = "where" ]; then
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$SHADOW"; else printf '%s\n' "$SHADOW"; fi
  exit 0
fi

sid="$(printf '%s' "${VERODIFF_SESSION_ID:-}" | tr -cd 'A-Za-z0-9._-' | cut -c1-64)"
[ -n "$sid" ] || sid="default"

# --- drop stale sessions ---------------------------------------------------
# A session whose newest snapshot is older than DAYS loses its ref, index and label, and
# an index or label left with no session goes too.
# Its objects go at the next gc once they are two weeks unreferenced - never sooner,
# so a snapshot another session is writing right now can never lose an object.
if [ "$KIND" = "prune" ]; then
  [ -d "$SHADOW" ] || exit 0
  days="${2:-30}"
  case "$days" in ''|*[!0-9]*) exit 0 ;; esac
  cutoff=$(( $(date +%s) - days * 86400 ))
  export GIT_DIR="$SHADOW"
  dropped=0
  while IFS=' ' read -r when ref; do
    old="${ref#refs/verodiff/session/}"
    [ "$old" = "$sid" ] && continue          # never the session asking
    [ "$when" -lt "$cutoff" ] 2>/dev/null || continue
    git update-ref -d "$ref" >/dev/null 2>&1 && dropped=$((dropped+1))
    rm -f "$SHADOW/index-$old" "$SHADOW/label-$old"
  done < <(git for-each-ref --format='%(committerdate:unix) %(refname)' refs/verodiff/session 2>/dev/null)
  # An index or label with no ref beside it - a session whose snapshot never landed, a
  # lock a killed git left behind - is dropped once its own file is DAYS old: a younger
  # one may belong to a session taking its first snapshot right now.
  while IFS= read -r file; do
    name="$(basename "$file")"
    old="${name#*-}"; old="${old%.lock}"
    [ "$old" = "$sid" ] && continue
    git show-ref --verify --quiet "refs/verodiff/session/$old" && continue
    rm -f "$file"
  done < <(find "$SHADOW" -maxdepth 1 -type f \( -name 'index-*' -o -name 'label-*' \) -mtime +"$days" 2>/dev/null)
  [ "$dropped" -gt 0 ] && git gc --quiet --prune=2.weeks.ago >/dev/null 2>&1
  exit 0
fi

[ -d "$SHADOW" ] || git init -q --bare "$SHADOW" 2>/dev/null || exit 0
printf '%s\n' "$TOP" > "$SHADOW/project-path" 2>/dev/null

# --- what the project's own .git says about its files ----------------------
# With GIT_DIR on the shadow, git reads the shadow's info/ and config, not the project's.
# So a file excluded only in .git/info/exclude (a personal .env, say) would be
# snapshotted, and a git-crypt or transcrypt file stored in plain text, because its
# clean filter is defined in .git/config. Mirror info/exclude and info/attributes, and
# carry the filters over - read from every scope git reads for the project, so an
# include.path or a worktree's config.worktree counts too, as `--local` alone would not.
COMMON="$(git rev-parse --git-common-dir 2>/dev/null)"
case "$COMMON" in /*) ;; *) COMMON="$TOP/$COMMON" ;; esac
filters=()
defined="|"          # the drivers that can clean: |name|name|
while IFS= read -r -d '' entry; do
  key="${entry%%$'\n'*}"
  filters+=(-c "$key=${entry#*$'\n'}")
  case "$key" in
    filter.*.clean|filter.*.process) name="${key#filter.}"; defined="$defined${name%.*}|" ;;
  esac
done < <(git config --null --get-regexp '^filter\.' 2>/dev/null)

# A file whose filter driver is defined nowhere would be stored as it is on disk - in
# plain text, if that driver was meant to encrypt it. Such files are left out entirely:
# taken off the session's index and excluded from the add. Looking costs a walk of the
# tree, so it happens only when some attributes file names a filter at all.
attributes_name_a_filter() {
  {
    cat "$TOP/.gitattributes" "$COMMON/info/attributes" 2>/dev/null
    cat "$(git config --path core.attributesFile 2>/dev/null \
           || printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/git/attributes")" 2>/dev/null
    git ls-files -z -- ':(glob)**/.gitattributes' 2>/dev/null \
      | while IFS= read -r -d '' f; do cat "$TOP/$f" 2>/dev/null; done
  } | grep -q filter
}
# A path as an exclude line that matches it: anchored, every wildcard and special
# character escaped. No line can hold a newline, so a newline in the name becomes `?`,
# which may match a few more names that differ from it there and nowhere else.
literal_pattern() { printf '/%s\n' "$(printf '%s' "$1" | tr '\n' '\001' | sed 's/[][*?\\!# ]/\\&/g' | tr '\001' '?')"; }
# A submodule (or any repository nested in the project) the index already holds as a
# gitlink makes `git add -A` run `git status` inside that repository, under its own
# config, which may name a command (core.fsmonitor, a filter); one it finds anew it only
# records. So every gitlink is taken off the index before an add. The entries are swapped
# to lines and back, so a path holding a newline stays whole.
drop_gitlinks() {
  local entry
  links=()
  while IFS= read -r -d '' entry; do links+=("${entry#*$'\t'}"); done \
    < <(git ls-files -s -z 2>/dev/null | tr '\0\n' '\n\0' | grep -a '^160000 ' | tr '\0\n' '\n\0')
  if [ ${#links[@]} -gt 0 ]; then
    printf '%s\0' "${links[@]}" | git update-index -z --force-remove --stdin >/dev/null 2>&1
  fi
}
unfiltered=()
unfiltered_lines=""
if attributes_name_a_filter; then
  while IFS= read -r -d '' path && IFS= read -r -d '' _ && IFS= read -r -d '' value; do
    case "$value" in unspecified|unset|set) continue ;; esac
    case "$defined" in *"|$value|"*) continue ;; esac
    unfiltered+=("$path")
    unfiltered_lines="$unfiltered_lines$(literal_pattern "$path")"$'\n'
  done < <(git ls-files -co --exclude-standard -z 2>/dev/null | git check-attr --stdin -z filter 2>/dev/null)
fi

mkdir -p "$SHADOW/info" 2>/dev/null
{ cat "$COMMON/info/exclude" 2>/dev/null; printf '%s' "$unfiltered_lines"; } > "$SHADOW/info/exclude.$$" 2>/dev/null
mv -f "$SHADOW/info/exclude.$$" "$SHADOW/info/exclude" 2>/dev/null
{ cat "$COMMON/info/attributes" 2>/dev/null; } > "$SHADOW/info/attributes.$$" 2>/dev/null
mv -f "$SHADOW/info/attributes.$$" "$SHADOW/info/attributes" 2>/dev/null

# A revert writes files, and how git turns line endings on the way out is the project's
# setting, not the shadow's: read it while git still reads the project's config.
eol=()
if [ "$KIND" = "revert" ]; then
  for key in core.autocrlf core.eol; do
    value="$(git config "$key" 2>/dev/null)" && eol+=(-c "$key=$value")
  done
fi

export GIT_DIR="$SHADOW" GIT_WORK_TREE="$TOP"

# --- revert one file of the newest step -------------------------------------
# PATH (and OLD_PATH, a rename's source) go back to what PARENT holds, but only while the
# working tree still holds what SHA recorded: an edit made since would be lost. The check
# reads the files the way a snapshot does - into an index of its own, filters and all -
# so a line-ending or clean filter cannot make an untouched file look edited. A path the
# parent lacks (a file the step created) is deleted. `check` stops after the check.
if [ "$KIND" = "revert" ]; then
  mode="${2:-}" sha="${3:-}" parent="${4:-}"
  shift 4 2>/dev/null || { echo failed; exit 0; }
  case "$mode" in check|apply) ;; *) echo failed; exit 0 ;; esac
  case "$sha$parent" in *[!0-9a-f]*|'') echo failed; exit 0 ;; esac
  paths=()
  for path in "$@"; do
    [ -n "$path" ] || continue
    case "/$path/" in */../*|*/./*|//*) echo failed; exit 0 ;; esac
    paths+=("$path")
  done
  [ ${#paths[@]} -gt 0 ] || { echo failed; exit 0; }
  export GIT_LITERAL_PATHSPECS=1 GIT_INDEX_FILE="$SHADOW/index-revert-$sid.$$"
  rm -f "$GIT_INDEX_FILE"
  # only what is on disk: a missing path fails the whole add, "did not match any files"
  present=()
  for path in "${paths[@]}"; do
    if [ -e "$TOP/$path" ] || [ -L "$TOP/$path" ]; then present+=("$path"); fi
  done
  [ ${#present[@]} -eq 0 ] ||
    git ${filters[@]+"${filters[@]}"} add -A --ignore-errors -- "${present[@]}" >/dev/null 2>&1
  now="$(git write-tree 2>/dev/null)"
  # On a mismatch, `changed` and then each path that differs, one per line: an entry
  # (mode, hash, path) on one side only.
  on_disk="$(git -c core.quotePath=false ls-tree "$now" -- "${paths[@]}" 2>/dev/null)"
  recorded="$(git -c core.quotePath=false ls-tree "$sha" -- "${paths[@]}" 2>/dev/null)"
  if [ -z "$now" ] || [ "$on_disk" != "$recorded" ]; then
    rm -f "$GIT_INDEX_FILE"
    echo changed
    LC_ALL=C comm -3 <(printf '%s\n' "$on_disk" | sed '/^$/d' | LC_ALL=C sort) \
                     <(printf '%s\n' "$recorded" | sed '/^$/d' | LC_ALL=C sort) \
      | sed 's/^\t//' | cut -f2- | LC_ALL=C sort -u
    exit 0
  fi
  if [ "$mode" = "check" ]; then rm -f "$GIT_INDEX_FILE"; echo ok; exit 0; fi
  umask "$PROJECT_UMASK"
  result=reverted
  for path in "${paths[@]}"; do
    if git cat-file -e "$parent:$path" 2>/dev/null; then
      git ${filters[@]+"${filters[@]}"} ${eol[@]+"${eol[@]}"} checkout "$parent" -- "$path" >/dev/null 2>&1 \
        || result=failed
    else
      rm -f "$TOP/$path" 2>/dev/null || result=failed
    fi
  done
  rm -f "$GIT_INDEX_FILE"
  echo "$result"
  exit 0
fi

# --- the turn in progress ----------------------------------------------------
# The snapshot it is measured from on the first line, then the diff from it to the working
# tree as it is now, with the options the module diffs with; or nothing. No commit and no
# ref, so no step, and nothing a later snapshot reads. It stages into a copy of the
# session's index, so only the files changed since are read again, and writes the objects
# into a folder of its own that the shadow's objects back: both are gone when it exits,
# so a read leaves nothing behind however often it runs.
LIVE_OBJECTS=""
# Deletes one folder a live read made, and only such a folder: right inside the shadow,
# named as mktemp names it, a folder and not a link.
drop_live_folder() {
  local dir="$1" name="${1##*/}"
  case "$name" in live-objects.??????) ;; *) return 0 ;; esac
  case "$name" in *[!A-Za-z0-9.-]*) return 0 ;; esac
  [ -n "$SHADOW" ] && [ "$dir" = "$SHADOW/$name" ] && [ -d "$dir" ] && [ ! -L "$dir" ] || return 0
  rm -rf -- "$dir"
}
drop_live_objects() {
  rm -f "$SHADOW/index-live-$sid.$$"
  drop_live_folder "$LIVE_OBJECTS"
}
# A read that was killed (SIGKILL runs no trap) leaves its folder behind: one older than
# a read can take is such a leftover.
case "$KIND" in
  live|pre)
    while IFS= read -r dir; do drop_live_folder "$dir"; done \
      < <(find "$SHADOW" -maxdepth 1 -type d -name 'live-objects.*' -mmin +5 2>/dev/null)
    ;;
esac
if [ "$KIND" = "live" ]; then
  base="$(git rev-parse -q --verify "refs/verodiff/session/$sid" 2>/dev/null)" || exit 0
  trap drop_live_objects EXIT
  LIVE_OBJECTS="$(mktemp -d "$SHADOW/live-objects.XXXXXX")" || exit 0
  export GIT_OBJECT_DIRECTORY="$LIVE_OBJECTS" GIT_ALTERNATE_OBJECT_DIRECTORIES="$SHADOW/objects"
  export GIT_INDEX_FILE="$SHADOW/index-live-$sid.$$"
  cp "$SHADOW/index-$sid" "$GIT_INDEX_FILE" 2>/dev/null || rm -f "$GIT_INDEX_FILE"
  if [ ${#unfiltered[@]} -gt 0 ]; then
    printf '%s\0' "${unfiltered[@]}" | git update-index -z --force-remove --stdin >/dev/null 2>&1
  fi
  drop_gitlinks
  err="$(git ${filters[@]+"${filters[@]}"} add -A --ignore-errors -- . 2>&1 >/dev/null)"
  case "$err" in *fatal:*) exit 0 ;; esac
  tree="$(git write-tree 2>/dev/null)" || exit 0
  [ -n "$tree" ] || exit 0
  printf '%s\n' "$base"
  # as the module reads a step: the shadow alone, no work tree, no index
  ( unset GIT_WORK_TREE GIT_INDEX_FILE
    git -c core.quotePath=false diff --no-color --no-ext-diff -M --src-prefix=a/ --dst-prefix=b/ \
      "$base" "$tree" 2>/dev/null )
  exit 0
fi

# --- the prompt, kept per session for the `post` snapshot that follows ------
# The module hands it over already cut to length, by characters. Never shorten it here:
# `cut -c` counts bytes and splits a multi-byte character, Cyrillic or emoji alike.
# A `pre` always rewrites it, even with no prompt text: otherwise a turn begun by an
# empty prompt would carry the previous turn's label.
label="$(printf '%s' "${VERODIFF_PROMPT:-}" | tr '\n\r\t' '   ')"
LABEL_FILE="$SHADOW/label-$sid"
if [ "$KIND" = "pre" ]; then
  [ -n "$label" ] || label="(no prompt)"
  printf '%s' "$label" > "$LABEL_FILE" 2>/dev/null
else
  label="$(cat "$LABEL_FILE" 2>/dev/null || true)"
fi
[ -n "$label" ] || label="(no prompt)"

# --- take the snapshot -----------------------------------------------------
REF="refs/verodiff/session/$sid"
export GIT_INDEX_FILE="$SHADOW/index-$sid"
# A lock left by a git that was killed (the module's timeout, a crash) would fail every
# later snapshot of the session. The module stops a snapshot after 20 seconds, so a lock
# over a minute old is such a leftover, and is dropped.
if [ -f "$SHADOW/index-$sid.lock" ] && [ -n "$(find "$SHADOW/index-$sid.lock" -mmin +1 2>/dev/null)" ]; then
  rm -f "$SHADOW/index-$sid.lock"
fi
# An excluded file the index already holds would still be updated: take it off first.
if [ ${#unfiltered[@]} -gt 0 ]; then
  printf '%s\0' "${unfiltered[@]}" | git update-index -z --force-remove --stdin >/dev/null 2>&1
fi
drop_gitlinks
# A file git cannot read (mode 000, a socket) is skipped, not the whole snapshot: without
# --ignore-errors git aborts, the index keeps its last state, and write-tree would record
# that - losing the turn, or on a new session's first snapshot, the empty tree that makes
# turn 1 the whole project. Anything still fatal (a lock, a full disk) takes no snapshot.
err="$(git ${filters[@]+"${filters[@]}"} add -A --ignore-errors -- . 2>&1 >/dev/null)"
case "$err" in *fatal:*) exit 0 ;; esac
tree="$(git write-tree 2>/dev/null)" || exit 0
[ -n "$tree" ] || exit 0

# --- submodules ------------------------------------------------------------
# A submodule (or any repository nested in the project) is a gitlink in the tree: the
# commit it points to, nothing of what is uncommitted in it. So each one gets a
# fingerprint, kept in the snapshot's message, and when it differs from the parent
# snapshot's the step says so even though its tree does not: "changes inside submodule
# X are not shown". A project with no gitlinks pays two reads of the index for this,
# here and in drop_gitlinks, filtered by grep: a bash loop over every entry cost 0.3 s on
# 20,000 files.
# The fingerprint runs no git inside the nested repository: its own config could name a
# command (core.fsmonitor, a filter) that git would run. It is a checksum of the size,
# modification time and name of each of its files, its .git left out, read with stat
# alone - the first SUB_FILES files only, so a huge one costs no more than that. It runs
# in a subshell of its own (the parentheses), so its cd stays inside it. Kept a function,
# never written inline in a multi-line $( ): bash 3.2 reads a quote inside a comment there
# as a real one, and the whole script stops parsing.
SUB_FILES=20000
fingerprint() (
  cd "$TOP/$1" 2>/dev/null || exit 0
  if stat -c %s . >/dev/null 2>&1; then format=(-c '%s %Y %n'); else format=(-f '%z %m %N'); fi
  find . -name .git -prune -o -type f -print 2>/dev/null | head -n "$SUB_FILES" \
    | tr '\n' '\0' | xargs -0 stat "${format[@]}" 2>/dev/null | cksum | tr ' ' '-'
)
# A path holding a tab or newline gets no fingerprint.
substate=""
while IFS= read -r -d '' entry; do
  path="${entry#*$'\t'}"
  case "$path" in *$'\t'*|*$'\n'*) continue ;; esac
  print="$(fingerprint "$path")"
  [ -n "$print" ] && substate="$substate$print $path"$'\n'
done < <(git ls-files -s -z 2>/dev/null | tr '\0\n' '\n\0' | grep -a '^160000 ' | tr '\0\n' '\n\0')
unset GIT_INDEX_FILE GIT_WORK_TREE

# The submodules whose fingerprint differs from the one the parent snapshot kept, one per
# line. One that is new or gone changes the tree itself.
moved_submodules() {
  local line old
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    while IFS= read -r old; do
      [ "${old#* }" = "${line#* }" ] && [ "$old" != "$line" ] && printf '%s\n' "${line#* }"
    done <<< "$before"
  done <<< "$substate"
}

parent="$(git rev-parse -q --verify "$REF" 2>/dev/null || true)"
changed=""
if [ -n "$parent" ]; then
  before="$(git log -1 --format='%(trailers:key=submodule-state,valueonly)' "$parent" 2>/dev/null)"
  [ -n "$substate" ] && [ -n "$before" ] && changed="$(moved_submodules)"
  if [ "$(git rev-parse -q --verify "$parent^{tree}")" = "$tree" ] && [ -z "$changed" ]; then
    exit 0   # nothing changed during this turn
  fi
fi

branch="$(git --git-dir="$TOP/.git" symbolic-ref --quiet --short HEAD 2>/dev/null || echo detached)"
msg="[$KIND] $label"$'\n\n'"session: $sid"$'\n'"branch: $branch"$'\n'"at: $(date '+%Y-%m-%d %H:%M:%S')"
# trailers, in the message's last paragraph, where `git log %(trailers)` reads them
while IFS= read -r line; do [ -n "$line" ] && msg="$msg"$'\n'"submodule-state: $line"; done <<< "$substate"
while IFS= read -r line; do [ -n "$line" ] && msg="$msg"$'\n'"submodule-changed: $line"; done <<< "$changed"

export GIT_AUTHOR_NAME="verodiff-snapshot" GIT_AUTHOR_EMAIL="claude@local"
export GIT_COMMITTER_NAME="verodiff-snapshot" GIT_COMMITTER_EMAIL="claude@local"

if [ -n "$parent" ]; then
  commit="$(printf '%s' "$msg" | git commit-tree "$tree" -p "$parent" 2>/dev/null)"
else
  commit="$(printf '%s' "$msg" | git commit-tree "$tree" 2>/dev/null)"
fi
[ -n "$commit" ] || exit 0
git update-ref "$REF" "$commit" >/dev/null 2>&1
# Plumbing never packs, so every blob would stay a loose object. gc --auto does nothing
# until there are enough of them, and prunes nothing younger than two weeks.
git gc --auto --quiet >/dev/null 2>&1
exit 0
