# VeroDiff - working notes

Context for continuing work on this repository. The current version is whatever
`plugins/vero-diff/.claude-plugin/plugin.json` says; no other file states one. The
plugin's name is always written **VeroDiff** (display) or `vero-diff` (key); the slogan
is *One turn, one diff.*

## Working rules

- **A question gets an answer, nothing else.** When the owner asks for information -
  "how does X work", "what about Y", "why is Z" - reply with the information and change
  no files. Do not edit, stage, create or delete anything as a side effect of answering.
- **Ask before changing anything that was not asked for.** If you spot something worth
  changing - wrong documentation, a bug, a stale reference, an obvious improvement - say
  what it is and why it should change, then wait for a yes. Noticing a problem while
  doing something else is a reason to report it, not a licence to fix it. Approval for
  one change never extends to the next thing you notice.
- **Never commit.** Do not run `git commit`, `git push`, `git tag`, `git rebase` or
  anything else that writes history - not even when the work is finished, the tree is
  clean and the change is obviously correct. Editing files and staging them is fine;
  creating a commit is the repo owner's call, always.
- **Finish with a really short commit description.** When an implementation is done, hand
  back a one-line commit message for the owner to use. One line, no body, no explanation
  wrapped around it.
- **Documentation describes the plugin as it is, not its history.** No "was decided",
  "replaced", "earlier design" or similar in any published file; a section that moves a
  user from an older release is the one exception.

## What this is

A Claude Code plugin that lets you review **what changed on each turn**. It is a
**mod**: one hooks module (TypeScript, function hooks) that takes a snapshot at each end of
a turn and draws the diff of each turn in a native pane - a sidebar in the terminal, a
panel in the desktop app's Code tab. The diff of a turn is `git diff` between two
snapshots.

The problem it solves: built-in `/diff` shows all uncommitted work at once because it has
no notion of where a turn started. *One turn, one diff.*

Repository `GomelHawk/VeroDiff`, plugin `vero-diff`, display name `VeroDiff`, command
`/vero-diff`, MIT. English only, by the owner's decision. Installed only from
[VeroPlugins](https://github.com/GomelHawk/VeroPlugins) (marketplace `vero-plugins`), the
one catalog for every Vero plugin; that repository's CLAUDE.md has the catalog rules and
the canonical source check, and its STANDARD.md the rules every Vero plugin follows.

**The temporary marketplace file.** `.claude-plugin/marketplace.json` (name
`verodiff-marketplace`, one entry, `./plugins/vero-diff`) is the marketplace VeroDiff had
before VeroPlugins, kept for a while and nothing more: Claude Code loads one hooks module
per plugin name, the copy whose `enabledPlugins` key comes first, so a person who
installed from the old marketplace runs that copy and never the VeroPlugins one while it
is enabled. Only a release through the old marketplace can show them the move row. The
file stays for release 1.3.1 and the 1.4 releases; 1.5.0 deletes it, together with the
exception in `tests/smoke.sh` (`LEGACY`), the `Validate the temporary marketplace file`
step in `ci.yml`, and the `vero-diff` line in VeroPlugins' `scripts/check-entries.sh`
`legacy_marketplace()`, whose CI fails until the file and the line are gone together. Its descriptions point at VeroPlugins; no README, no
message and no module names the old marketplace, so nothing visible says how to install
from it.

## Repository layout

```
VeroDiff/                                  the plugin's repository (the catalog is VeroPlugins)
├── .claude-plugin/marketplace.json        temporary: the old marketplace, so earlier installs get the move (see above)
├── .gitattributes                         forces LF: snapshot.sh and the scripts are bash
├── .github/workflows/ci.yml               manifests + plugin test, shell lint, smoke, endings
├── .github/workflows/release.yml          a v* tag tells VeroPlugins' CI to re-check the entry
├── .github/dependabot.yml                 watches the CI actions; there are no deps
├── assets/                                logo.png, horizontal-logo.png
├── tests/smoke.sh                         snapshot.sh's suite: git + bash only
├── install.sh                             validate -> add VeroPlugins -> plugin install
│                                          (--scope project|local DIR for a project)
├── uninstall.sh                           plugin uninstall (+ --scope, --purge)
├── CLAUDE.md                              this file
├── CONTRIBUTING.md                        testing, CI, publishing: for maintainers
├── README.md                              user-facing docs
└── plugins/vero-diff/                     the plugin, name "vero-diff"
    ├── .claude-plugin/plugin.json         manifest: version, "types" contract
    ├── hooks/hooks.json                   { "modules": ["./register.tsx"] }, nothing else
    ├── hooks/register.tsx                 the mod: snapshots, /vero-diff, the pane, stopped mode
    ├── hooks/steps.ts                     pure parsing of git output (no `$`), tested
    ├── hooks/source-check.ts              the source check: byte-identical copy of VeroPlugins/shared/hooks/
    ├── types/index.d.ts                   $.state contract: PluginState['vero-diff']
    ├── tests/steps.test.ts                `claude plugin test`: steps.ts
    ├── tests/source-check.test.ts         `claude plugin test`: the source check's table (copy of VeroPlugins/shared/tests/)
    ├── tests/pane.test.ts                 `claude plugin test`: the pane, both surfaces, stopped mode
    └── scripts/snapshot.sh                snapshot / where / prune / revert; called by the module
```

## How it works

**Snapshot mechanism.** `scripts/snapshot.sh pre|post` takes one snapshot. It sets `GIT_DIR` to a
bare repo in the cache and `GIT_WORK_TREE` to the project, stages everything into a
private index with `git add -A`, writes a tree, and chains it onto a ref with
`git commit-tree` + `git update-ref`. No object ever lands in the project's `.git`;
`.gitignore` is still honoured because git reads it from the work tree. What git would read
from the project's own `.git` instead is carried over by hand: `info/exclude` is copied into
the shadow on every run (`info/attributes` too), and the project's `filter.*` entries go
to `git add` as `-c` - read from every scope, not `--local`, which misses `include.path`
and `config.worktree`. A file whose filter is named but has no `clean`/`process` anywhere
is taken off the session's index and excluded; that `check-attr` walk runs only when some
attributes file mentions `filter`. It first unsets every variable `git rev-parse --local-env-vars` lists, so nothing
inherited can point it elsewhere. `git add --ignore-errors` skips a file it cannot read
rather than aborting; a still-`fatal` add takes no snapshot. If the tree is unchanged from
the parent snapshot, no commit is made; after one is, `git gc --auto` packs the loose
objects once there are enough of them. Its input is the environment -
`VERODIFF_SESSION_ID`, `VERODIFF_PROMPT`, `CLAUDE_PROJECT_DIR` - so it needs no JSON
parser, and it always exits 0. `snapshot.sh where` prints the shadow repo's path and is
the only place the cache layout is computed; `snapshot.sh prune DAYS` drops sessions whose
newest snapshot is older than DAYS (never the asking session), and index or label files
with no ref that are DAYS old themselves, and runs
`git gc --prune=2.weeks.ago`, so a snapshot another session is writing cannot lose an
object. `snapshot.sh revert check|apply SHA PARENT PATH [OLD_PATH]` serves the pane's
Revert (see **The pane**). `snapshot.sh live` serves the turn in progress: it stages into a
throwaway copy of the session's index (`index-live-<sid>.<pid>`), writes the objects into
a folder of its own (`live-objects.XXXXXX` in the shadow, the shadow's objects as its
alternate), writes a tree and prints the session's newest snapshot on the first line, then
`git diff` from it to that tree with the module's options - no commit, no ref, so no step.
An EXIT trap removes the index and the folder, `drop_live_folder()` deleting only a folder
of exactly that name right inside the shadow, never a link; a folder a killed read left is
swept by the next `live` or `pre` once it is over 5 minutes old. So a read stores nothing,
however often it runs. Before each `git add` (snapshot and `live`), `drop_gitlinks()` takes
every gitlink off the index, and a session's `index-<sid>.lock` over a minute old (a git
killed by the module's timeout) is removed before a snapshot's add. The script runs under
`umask 077`, and a revert puts the caller's umask back before it writes files.

**Who calls it.** The hooks module, through `$.process.run([bash, snapshot.sh, ...])`
(`script()` in `register.tsx`; `bash` is the Git Bash Claude Code names in
`CLAUDE_CODE_GIT_BASH_PATH` on Windows, plain `bash` elsewhere - Windows' own `bash.exe`
starts WSL, which cannot open the plugin's folder. With a Git Bash named, git and the
other Unix tools the module runs (`env`, `du`, `rm`) go through it too, `unix()`, with
`MSYS_NO_PATHCONV=1` so no argument is rewritten; `where` then prints the store as
`C:/...` (`cygpath -m`), a spelling git and Git Bash both read. A script that does not
end with 0 is a bash that could not run it: `NO_SCRIPT` in the pane) with `cwd` and `CLAUDE_PROJECT_DIR` set to
`$.session.root()`: `pre` on `turn.start` (with the prompt, cut to 100 characters by
`promptLabel()`), `post` on `turn.complete` of the main agent, then the pane reloads and
the band above the prompt follows; `live` after a tool that may write files (see **The turn
in progress**). `prune 30` runs from `session.start` in the background, at most
once a day (`$.store` key `prunedAt`). There are no command hooks, so `/hooks` lists
nothing for VeroDiff.

**Storage.** `~/.cache/verodiff/<basename>-<md5-of-abspath>.git`, one bare repo per
project. Override with `VERODIFF_DIR`. Deliberately *not* `${CLAUDE_PLUGIN_DATA}`, so the
location does not depend on how the plugin was loaded. `claude plugin uninstall` does not
remove snapshots; `/vero-diff purge` (this project), `uninstall.sh --purge` (all: a
`<name>-<hex>.git` bare repository holding the `project-path` file `snapshot.sh` writes
into every store it makes; any other is left and named) and the
daily prune (sessions idle 30 days) do. The module asks `snapshot.sh where` for the path
rather than computing it, so the two can never disagree.

**Per-session isolation.** Each session gets `refs/verodiff/session/<session_id>`, its own
index file and its own label file, so two sessions in one repo never race on
`index.lock` or corrupt each other's step list. The module passes `$.session.id()`. The
pane shows the current session only - by the owner's decision there is no session
picker: other sessions' edits would only confuse.

**Known limitation.** Two sessions sharing one working tree will see each other's edits in
their turn diffs. A snapshot is of the whole tree and cannot attribute changes. The answer
is a separate `git worktree` per session; do not try to solve this with refs.

**Submodules.** `git add -A` records a submodule (or any nested repository) as a gitlink,
the commit it points to, so its uncommitted work is in no tree. No git runs inside one:
its own config could name a command (`core.fsmonitor`, a filter) that git would run there.
A gitlink already in the index makes `git add -A` run `git status` inside it, one found
anew is only recorded, so `drop_gitlinks()` takes them all off the index before each add.
Each gitlink gets a fingerprint - `cksum` of size, mtime and name (`stat -c` on GNU,
`stat -f` on BSD) of its first 20,000 files (`SUB_FILES`), `.git` left out, ignored files
counted - kept as a `submodule-state` trailer. When one present in both snapshots differs
from the parent's (`moved_submodules()`), the commit is made even with an unchanged tree
and names it in a `submodule-changed` trailer; a gitlink added or removed changes the tree
itself; `LOG_FORMAT` reads
those as a field, and the pane, the band and `last` say "Changes inside submodule X are
not shown." Showing the diff itself would mean a shadow per submodule; nobody has asked.

**The pane.** `ui.render` on `{ component: 'Pane', requestId: 'vero-diff' }`. State is one
atom, `view` (`$.state`, typed by `types/index.d.ts`); the drawing only reads it, the
handlers and events write it. `reload()` reads the log and the shown step's diff first and
writes steps, index and files in one `update` (`showing()`), so the pane never draws a new
step's title over the old step's files. Turn numbers past one read of `LIMIT` (200)
snapshots continue from `turnsBefore()`, a `rev-list --count` of the older `[post]`s. Each file is a `<Code format="diff">`. Buttons Older /
Newer / Latest / Refresh, plus Hide on `e.surface === 'terminal'` only (the desktop has
its own close mark). With more than one file the step opens with a list (`summary`):
each name jumps to its file (`file:<path>` key, `$.ui.scroll`) and each file ends with
**↑ Files** (`top:<path>`) back up. Each file's name (`fold:<path>`) folds it to one line
and ticks it in the list. Folds are `view.collapsed`, kept only while `view.shownSha`
stays the same: by the owner's decision, showing any other step or a new turn landing
means the step was accepted, so `loadStep()` drops them; re-reading the same step
(Refresh, `last`, the tool) keeps them. Nothing about folds is remembered beyond that.
A new session starts with the pane closed: nothing opens it but `/vero-diff` or the band's
**Show diff**. Whether a session's pane is open is `$.store` key `openSessions`, the ids of
the sessions whose pane was open, newest last, at most `OPEN_KEEP` (50) (`rememberOpen()`):
added by an asked open and at each main `turn.start` while `view.isPaneOpen` (so a pane
left open through a `/clear` is kept under the new id once that conversation has a turn),
taken out by Hide and the person's close (not an unload). `session.start` opens the pane
unasked when the session's id is in it (`wasOpen()`): `claude --continue` / `--resume`
return under the session's own id, and a reload of the module mid-session is the same
case. A new id is never in it. A store that rejects leaves the key as it was and never
throws: the turn's `pre` snapshot comes after `rememberOpen()`.

Each hunk is its own `<Code>` (`FileDiff.hunks` is a `Hunk[]`), so a file is drawn a page
at a time: `shownHunks()` gives about one Code element's worth (`MAX_HUNK_CHARS`) per
press of **Show more** (`more:<path>`, counted in `view.pages`); a hunk too long for one
Code is cut by `fitHunks()`, and a file keeps at most `MAX_FILE_CHARS` (200,000). Under
each hunk, **Ask about this** (`ask:<path>:<n>`) appends `askAbout()`'s text - path,
lines of the added code, the turn - to the prompt box with `$.prompt.fill`; it never
submits, and never pastes the hunk. Only a fill the box refused is toasted. A path with
a hidden character (`hasHidden()`: `\p{Cc}`, `\p{Cf}`, U+2028/2029 - tab and newline
too) is never filled: the press toasts instead, and the name is drawn by `shown()`, each
such character as `<U+XXXX>`; such a file gets no Edit and no Code `path`.

**Edit** (`edit:<path>:<n>`) sits beside it while `/vero-scritto` is VeroScritto's own
command (`view.scritto`):
`$.command.run({ command: 'vero-scritto', args: '"<top>/<path>" --line <n>' })` from the
press, never from a hook the turn waits on (the engine refuses `$.command.run` there).
`<top>` is `git rev-parse --show-toplevel` from `$.session.root()` (`projectTop()`), as
the diff's paths start there and the session's folder may be below it; `<n>` is
`editLine()`, the hunk's first added line, or its new-side start for removals only.
`view.scritto` is `isCommandOf($.command.list(), 'vero-scritto', 'vero-scritto')`: a
command of that name is listed and every one of that name has `source: 'plugin'` and
`plugin: 'vero-scritto'`, so neither a settings line nor a look-alike command draws it.
It is read in `session.start` after `next(e)` (VeroScritto registers its command in its own
`session.start`; with it the step is read again for `view.gone`), in each main
`turn.start`, and again at the press, which runs nothing when it no longer holds;
`session.end` leaves it, so it holds across `/clear`. No Edit for a deleted file, a binary one (no hunks), a reverted
one, or one in `view.gone`: the shown step's paths `$.fs.exists` denies, read with the
files (`goneOf()`) only while VeroScritto is enabled. VeroScritto toasts itself when it
cannot open a file; a failed run toasts here.

**Since the last turn.** With no turn open, `readLive()` reads the same `snapshot.sh live`
as the person's own changes since the newest snapshot: a `view.live` step titled `since
the last turn (your own changes)` with no `turn`, so Ask says `changed outside a turn` and
there is no Revert. It is read only when asked for - the pane's Refresh (`show`), and
after a Revert without taking the screen - and never by a timer; the next `turn.start`
hides it, and that turn's `pre` snapshot records the changes. `/vero-diff last` and the
model's tool never include it: what the person changed by hand is not handed to the model.

**The turn in progress.** While a main turn runs, `view.live` is a step that is never in
`view.steps`: sha `live` (`LIVE`), title `current turn (in progress)`, `parent` the
session's newest snapshot (the turn's `pre`, or the snapshot before it when the tree had not
moved), `turn` the number the turn will get, so Ask names it. `readLive()` runs `snapshot.sh
live`, takes the first line as `parent` and the rest as the diff; a diff with no files
means no live step (none appears, one that was there goes). The `tool.call` hook (no matcher, `.catch` that
replays `next`) awaits the tool, then, for `Edit`, `Write`, `NotebookEdit` and `Bash`
(`LIVE_TOOLS`) inside a running main turn - a subagent's call too - starts `liveSoon()`
without awaiting it: one read now, then `$.clock.sleep(LIVE_GAP_MS)` (2 s), and one more
read if a tool ran meanwhile - never two at once, never polling. It shows on screen the
first time it has files and when Newer (from step 1) or Latest asks for it; a read keeps it
current only while it is the shown step, and its folds stay across reads (same `shownSha`).
Not drawn on it: Revert, the step counter (a `temporary ...` line instead). The band,
`last [N]` and the tool read `view.steps` only, and `rememberLatest()` takes the band's
counts only while `shownSha` is step 1's. `reload(false)` (Refresh of the list, `last`,
the tool) leaves it on screen; Refresh on it reads it again. It goes - `liveTurn` is
bumped, so a read already under way writes nothing - at `turn.complete` (after the reload
that shows the turn's own step; an aborted turn too), at a new main `turn.start` (the
stuck-turn guard), at `session.start` and `session.end` (`/clear`), and on `purge`.

**Revert** (`revert:<path>`, then `revert-yes:` / `revert-no:`) puts one file of the
**newest step only** back to the step's parent, never while a turn runs
(`view.isTurnOpen`) - by the owner's decision, so an older step can never be reverted
over the steps after it. Two presses, both through `snapshot.sh revert`: `check` adds the
path(s) into a throwaway index (filters and all, as a snapshot reads them) and compares
with the step's tree, printing `ok` or `changed`; `apply` checks again, then
`git checkout PARENT -- path`, or deletes a path the parent lacks; a rename passes both
paths. A file edited since is `view.unrevertable`, never overwritten. A failed `check`
prints `changed` and then the paths that differ, one per line.

**Revert all files of this turn** (`revert-all`, then `revert-all-yes` / `revert-all-no`)
sits after the last file once at least two files are left unreverted, and passes every one
of them - past `MAX_FILES` too - to one `snapshot.sh revert`. By the owner's decision it is
**all or nothing**: the script checks every path before writing any, and a refusal names
the first edited file in `view.allNote` (a rename's source mapped back to its new name).
Per-file Revert stays beside it. `confirming`, `isConfirmingAll`, `allNote`, `pages` and
`unrevertable` clear with the folds; `view.reverted` is filled again from
`view.revertedBy` (the reverted paths of each step, by its sha, for the session), so a
step shown again still marks and folds the files that went back.

**Another session.** `reload()` reads every session's ref date (`git for-each-ref`);
`otherSessionAt()` returns HH:MM when another session's newest snapshot is under 15
minutes old, and the pane's header and the band warn. The sessions a `/clear` ended in
this process (`view.clearedSessions`) are never another session. A snapshot is only made when the
tree moved, so a recent one means recent edits.

**The band.** One row above the prompt (`ui.render` on `AbovePrompt`): the newest step
(`view.latest`, from `stepSummary()` in `steps.ts`, kept for step 1 whichever step the pane
shows) and, while `view.isPaneOpen` is false, **Show diff**, which opens the pane as the
command does. Its **×** (`hide-band`) removes it entirely - the hook returns `next(e)`, so
no row is left - and `$.store` key `isBandHidden` keeps it gone across sessions until
`/vero-diff band`. It steps aside for a survey and draws nothing with no steps. It
replaced `$.ui.status` in 1.1.1 - see the gotcha below. The band is one site that every
plugin's hook passes in turn: VeroDiff draws its row and then **what `next(e)` drew
beneath it** (VeroDotto's rows, say), in one column, so neither plugin hides the other;
before, the plugin first in line drew alone until its row was closed.

**The command and the tool.** `/vero-diff` opens the pane, `/vero-diff last [N]` answers
`command.run` with `{ text }` - markdown the model reads too - and `/vero-diff purge`
deletes the project's shadow repo. The model has the same diff as the tool
`mcp__vero-diff__turn_diff` (`{ step? }`), registered in `session.start` and served by a
`tool.call` hook, registered before the one on every tool: beneath another of the plugin's
hooks on the same event, a hook that fails is skipped and its `.catch` answer does not
stand. Both are built by `lastDiff()`, which the model reads: each file's
absolute path (a rename's two) goes to `$.tool.check({ tool: 'Read', input: { file_path } })`,
a file answered `deny` is left out of the diff and the stat (`--literal-pathspecs ... --`
the kept paths), and one line says how many were; a check that fails counts as allowed.
The pane is the person's and shows every file. Everything is English only, by the owner's
decision.

**Source check.** VeroDiff works only when installed from VeroPlugins. `checkSource()`
reads `sourceOf($.plugin.root)` from `hooks/source-check.ts` (the canonical copy is
`VeroPlugins/shared/hooks/source-check.ts`; CI there fails when this copy differs):
`home` is a root under `plugins/cache/vero-plugins/`, `dev` a root with no `plugins/cache`
segment (`--plugin-dir`, `CLAUDE_CODE_PLUGIN_DIRS`, `claude plugin test`), `foreign` any
other marketplace's cache folder. The engine gives a plugin no provenance of its own, so
the path is the check. A `dev` copy also reads `$.env.get('VERO_TEST_ROOT')` and takes
its source from that path when set - the test seam; only a dev copy consults it, so no
installed copy can opt out. A `home` copy then reads `$.settings.read({ source })` for
`user`, `project` and `local` and `legacyCopies()` finds an older copy of `vero-diff`
still enabled under another marketplace; such a copy counts only when its install folder
exists (`$.fs.exists(cacheDirOf())`, a failed check counting as absent), so a settings
line alone never stops the plugin. Both decided in `session.start` before anything
else and re-read by `refreshSource()` on `turn.start` - every turn while stopped, so the
old copy's removal is seen at the next Enter, and at most every 10 s (`RECHECK_MS`,
`$.clock.now()`) while working - kept in `view.source` and `view.legacy`. While stopped (`isStopped()`): no snapshots, no `$.tool.register`, no
prune, no pane (one left open draws `TOAST.paused`, one dim line), the command and the tool answer the
move message (`stoppedMarkdown` / `legacyMarkdown`), one toast at `session.start`, and
the band draws the stopped row whatever `isBandHidden` says: `stoppedBand` with a
button per command (`vero-diff-move:1..4`, `MOVE_LABELS`) that fills `moveSteps()` into
the prompt box with `$.prompt.fill({ mode: 'replace' })`, or `legacyBand` with one per
command (`vero-diff-move:remove-1..2`, `removeSteps()`), then `RESTART_NOTE`; no ×. The
old marketplace's removal is offered only for one named `vero…` (`isVeroMarketplace()`):
any other may hold plugins the person uses. A draft in the box
is asked about first (`view.confirmingFill`, `REPLACE_QUESTION`, keys `:replace` /
`:cancel`); a refused fill toasts `fillRefusedToast`. Nothing runs by itself, and the
snapshot cache is never touched while stopped.

## Gotchas discovered the hard way

Re-deriving these costs an afternoon each. The 0.1.x gotchas about skills, `` !`cmd` ``
injection and the bash viewer's panes are in git history (CLAUDE.md before 1.0.0), should
any of that come back.

**Plugin and distribution**

- **Never declare `hooks` in `plugin.json`.** `hooks/hooks.json` is auto-discovered;
  naming it in the manifest loads it twice and the entire plugin fails to load.
- **`hooks.json` names the module and nothing else.** A command hook beside `modules`
  passes `claude plugin validate` but would take every snapshot twice. `tests/smoke.sh`
  asserts the exact content.
- **Never add a top-level `bin/`.** claude.ai rejects a plugin with one when distributed
  through Organization settings. 1.0 removed it; the smoke test guards it.
- **`version` in `plugin.json` pins the plugin.** Users keep the cached copy until the
  string changes. Bump it on every release. Never put a `version` in the catalog entry -
  the catalog is VeroPlugins, whose CLAUDE.md has the catalog's own gotchas (`renames`,
  reserved names, the permanent catalog name).
- **A plugin cannot read its own provenance.** `$.plugin` has `name` and `root` only; the
  loader's `<name>@<marketplace>` is on the `plugin.register` event, which a plugin
  cannot hook for itself. Hence the path-based source check.
- **`$.settings.read({ source: 'user' | 'project' | 'local' })`** returns that one file's
  object, `enabledPlugins` included (`<plugin>@<marketplace>: true`), with no prompt; a
  source with no file answers `{}`.
- **`$.env.get` takes a string literal**; `claude plugin validate` lists the names read
  (`VERO_TEST_ROOT`).
- **A `tool.call` matcher must be a literal string.** A template literal
  (`` `mcp__vero-diff__${TOOL}` ``) validates but the validator reads it as `tool=?`.
- **Every hook but `session.start`, `turn.start` and `session.end` ends with a `.catch`.**
  A hook that throws is skipped; `claude plugin validate` flags `ui.close`, `tool.call`
  and a render that replaces the engine's drawing without one. The handler is `next(e)`
  on the engine's own events (there it answers what the hook's own `next` settled to and
  runs nothing twice), `{ text: TOAST.error }` for `/vero-diff`, a deny for `turn_diff`,
  one dim line (`TOAST.unreadable`) and Refresh for the pane (its press also asks
  `$.ui.invalidate('ui.render')`: a drawing that failed may have read no state to be drawn
  again on). A promise nobody awaits ends in a `.catch` too: a press goes through
  `pressed()`, a `$.ui.scroll` toasts its refusal, and a toast built from a read that may
  have fallen back is never empty.
- **`--scope project|local` writes to the current directory's `.claude/`.** Both
  `claude plugin marketplace add` and `claude plugin install` take `--scope`, and both
  write where they run. So `install.sh --scope project` takes the project's DIR and runs
  there, and declares VeroPlugins, not the clone's path, which no teammate has.
- **The mod API is early access.** The engine's own declaration says the surface may
  change between releases. Re-run `claude plugin validate` and `claude plugin test` against
  each new Claude Code release before cutting one of ours.

**Turns and snapshots**

- **Snapshot on `turn.start`, never on `prompt.submit`.** A prompt typed while a turn
  runs fires `prompt.submit` at Enter, mid-turn, which would split that turn in two.
- **Guard against subagent turns, but not forever.** `openTurnAt` is set at a main turn's
  start and cleared at its `turn.complete` (`e.agentId === undefined`), so a subagent's
  turn never takes a `pre` snapshot inside the main one. `turn.start` carries no agent id,
  so the guard is all there is - and a `turn.complete` that never arrived would stop
  snapshots for the rest of the session. Hence the reset in `session.start` and
  `session.end`, and the 6-hour staleness limit (`STALE_TURN_MS`).
- **`/clear` fires `session.end` (`reason: 'clear'`) and no `session.start`.** The process
  goes on under a new session id, so the pane would keep showing the old session's steps,
  and the old session's recent snapshots would read as another session's; the
  `session.end` hook empties the pane and adds the ended id to `view.clearedSessions`.
- **A message sent mid-turn ends the turn.** The steps since it land when the
  continuation finishes; until then the pane shows the continuation as the turn in
  progress, measured from the message, not from the prompt before it. Not a bug, but it
  reads like one.
- **`turn.complete` fires for an interrupted turn too** (`reason: 'aborted'`), so an
  interrupted turn is its own step - unlike 0.1.x, whose `Stop` hook did not fire.
- **`$.process.run` time does not count against a hook's budget**, which is what makes
  awaiting `git add -A` inside `turn.start` safe. Its own default timeout is 30 s; the
  module passes 20 s, as the old command hook's `timeout` did.

**What the person sees**

- **Never show `[pre]` / `[post]` to a user.** They are snapshot kinds, not turns. A
  `post` snapshot is a turn and is numbered; a `pre` snapshot only becomes a step when the
  tree moved without a turn finishing (`edits outside a turn`), and labelling it with the
  prompt that follows it would claim that prompt caused changes that predate it.
  `parseLog()` in `hooks/steps.ts` owns this vocabulary, and its test asserts it.
- **The oldest snapshot of a session has no parent and is no step.** Its diff is the whole
  tree: no edit, and on a big project a huge one. The owner dropped it in 1.0; it is still
  taken, as the point turn 1 is measured from.
- **Turn numbers are counted from the oldest snapshot forward**, so they stay stable while
  the newest-first step index shifts with every new turn.
- **A `Code` element holds at most 10,000 characters**, and only tab and newline as
  control characters. `clean()` strips the rest - C0, DEL and C1 (U+0080-U+009F) - from
  hunks, step titles (`parseLog()`) and errors (a CRLF file's `\r`, an ESC, a U+0085 would
  otherwise get the whole tree refused); format characters in code are left as they are.
  A file name drawn as a label goes through `shown()` instead (macOS `Icon\r` reads
  `Icon<U+000D>`), and a Code `path` holding a control character is refused too; keys and
  the path actions use stay as they are.
- **A diff cut mid-hunk no longer parses** and `Code` draws it as plain text, colouring
  and syntax highlighting gone. `fitHunks()` keeps whole hunks, and when even the first is
  too long, keeps what fits and rewrites its `@@` header to count exactly those lines.
- **Cut text by characters, never with `cut -c`.** GNU `cut` counts bytes, so a Cyrillic
  prompt was split through a character and git showed the stray byte as `Ñ`. The module
  cuts (`promptLabel()`); `snapshot.sh` never shortens the label.
- **Take a file's path from `rename to` / `+++ b/` / `--- a/`, never from the
  `diff --git` header alone.** A path holding ` b/` splits the header in the wrong place,
  a person's `diff.noprefix` or `diff.mnemonicPrefix` changes the prefixes, and `+++`
  ends with a tab when the path holds a space. Every diff runs with `DIFF_OPTIONS`
  (`--src-prefix=a/ --dst-prefix=b/`) and `core.quotePath=false`; `pathOf()` and
  `unquote()` in `steps.ts` read the rest.
- **A diff of a markdown file contains fences of its own.** `/vero-diff last` wraps the
  diff and its stat each in a fence one backtick longer than the longest run inside it
  (`fenceFor()`), and a path in its text as inline code (`codeSpan()`), never in emphasis.
- **The desktop app draws a diff without syntax highlighting.** `<Code format="diff">`
  gets token colours in the terminal, but the desktop colours only the added and removed
  lines - with `path`, and with `language` named outright (`languageOf()`) alike, which
  was tried and changed nothing. Nothing in the plugin can fix it; the README says so.
- **`⚠` is drawn wider than its one cell** in many terminal fonts and covers the space
  after it (`⚠another session here`), so it is always followed by two spaces (`WARN`).
- **Do not use `$.ui.status` for good news.** The engine draws a plugin's status as a
  pinned notice: a `⚠` and the plugin's name in front of the text, neither of which the
  call can turn off. A summary there read as a warning, with the name twice
  (`⚠ vero-diff: VeroDiff: turn 1 ...`). The band draws its own row instead.
- **The desktop scrolls only to a Button's key, not a Box's.** `$.ui.scroll({ to: { key } })`
  at a keyed `Box` worked in the terminal and was refused in the desktop app with
  "no element of its own is drawn under that key" - and it says so only in `{ deny }`,
  which 1.1.0 swallowed. Jumps now aim at Buttons (`fold:<path>` heads each file,
  `goto:<first path>` heads the list), and a refusal is toasted with the surface.
- **The plugin's own `$.ui.close` skips its own `ui.close` hook.** Only a close by the
  person (the desktop's mark) or an unload passes through it, so the terminal's Hide
  left `isPaneOpen` true and Show diff never appeared. `closePane()` records the close
  itself before closing; the hook stays for the person's close.
- **A pane opened unasked waits for 144 terminal columns.** `/vero-diff` (asked) places it
  at any width. On a surface where it cannot dock, `$.ui.open` says `isPlaced: false`.
- **`$.store` is per plugin, not per project**, so `isBandHidden` hides the band
  everywhere; `openSessions` is keyed by session id, which no two projects share.
- **Hotkeys need the pane to hold the focus** (a click, or `Ctrl+x Tab`); from the prompt
  they would eat typed letters, so the engine never routes them there.

**Shell and portability**

- **No quote in a comment inside a multi-line `$( )`.** bash 3.2 finds the closing `)`
  without skipping comments, so `# the submodule's index` there opened a string and the
  whole of `snapshot.sh` failed to parse on macOS - every snapshot lost - while bash 5 and
  ShellCheck saw nothing. 1.1.2 shipped it. Put such code in a function. To check on
  Linux: `docker run --rm -v "$PWD":/r:ro bash:3.2 bash -n /r/plugins/vero-diff/scripts/snapshot.sh`.
- **git 2.22 is the floor.** `LOG_FORMAT`'s `%(trailers:key=...,valueonly,separator=...)`
  arrived then; an older git prints the placeholder as text and every step would name a
  "submodule". The README's Requirements says so.

- **Clear inherited git variables, in the script and in the module.** A `GIT_DIR` or
  `GIT_OBJECT_DIRECTORY` set by whoever started Claude Code (a git hook, a wrapper) is
  inherited - `$.process.run`'s `env` is laid *over* the host's - and would send writes into
  the project's own `.git`. `snapshot.sh` unsets the `--local-env-vars` list first;
  `git()` in `register.tsx` runs `env -u ... git --git-dir=<shadow>`.
- **One unreadable file aborts `git add -A`**, the index keeps its last state, and
  `write-tree` then records that - a lost turn, or on a new session the empty tree that
  makes turn 1 the whole project. Hence `--ignore-errors`, and no snapshot on `fatal:`.
- **The shadow reads its own `info/exclude` and `config`, not the project's.** Hence the
  copy and the `-c filter.*`; without them a `.env` excluded there was snapshotted and a
  git-crypt file stored in plain text.
- **Never loop in bash over every index entry.** `while read` over `git ls-files -s` cost
  0.3 s on 20,000 files; `tr '\0' '\n' | grep '^160000 '` costs 5 ms. A snapshot of a
  project with no submodules and no filters must stay near what 1.1.1 cost (0.05 s there,
  0.10 s now, all of it fixed process starts).
- **An empty array under `set -u` is "unbound" in bash 3.2.** Expand one that may be
  empty as `${arr[@]+"${arr[@]}"}`.

- **Target bash 3.2, not the bash you have**, in every `.sh` file. macOS still ships 3.2
  as `/bin/bash`, so `mapfile`/`readarray` and a fractional `read -t` are off limits.
  `tests/smoke.sh` greps for both, and the macOS CI job is the only place this is
  genuinely exercised - and the only place `snapshot.sh`'s `md5 -q` branch runs.
- **On macOS `mktemp` says `/var/...` and git says `/private/var/...`.** The shadow repo is
  keyed on git's toplevel, so anything that recomputes the key (the smoke test does) must
  hash `git rev-parse --show-toplevel`, not the path it created.
- **`/vero-diff purge` must not trust the path blindly.** It deletes only a path shaped
  like `<abs dir>/<name>-<hex>.git` (`isShadowPath()`) that git calls a bare repository.
  Do not narrow it to `/verodiff/` in the path - that breaks a legitimate `VERODIFF_DIR`.
- **Do not assert on a count of files in `.git/objects`.** Git repacks loose objects
  whenever it feels like it, so the count legitimately *falls* mid-test. The invariant is
  that VeroDiff never **adds** an object: diff the sorted object lists and require the
  added set to be empty.
- **A missing path fails the whole `git add`** ("pathspec did not match any files"), so
  `revert`'s check adds only paths on disk - a rename's source, absent by then, would
  otherwise make every rename look edited.
- **`revert apply` writes with the project's `core.autocrlf`/`core.eol`**, read before
  `GIT_DIR` moves to the shadow. The shadow sees only the global config, and a project
  that sets `input` locally got CRLF files back on a machine whose global says `true`.
- **`.gitattributes` pinning `eol=lf` is load-bearing, not tidiness.** `core.autocrlf=true`
  is the default on Windows installs of git, so a clone without it hands the user a
  `snapshot.sh` that dies with `/usr/bin/env: 'bash\r': No such file or directory`.

## Testing

Three checks, all run by CI, none needing an account or the network:

```bash
tests/smoke.sh                                       # snapshot.sh + repo hygiene: git + bash only
claude plugin test ./plugins/vero-diff               # steps.ts, source-check.ts, the pane and stopped mode

claude plugin validate ./plugins/vero-diff           # manifest, hooks module, state contract
claude plugin validate ./plugins/vero-diff --strict  # for CI
```

`claude plugin validate` reads the module the way the engine will - every hook, every
`$` call, every `$.state` key against `types/index.d.ts` - but it does not type-check.
Loading the plugin once with `--plugin-dir` makes the engine write its declarations into
`plugins/vero-diff/.claude-plugin/types/` (self-ignored) and a `tsconfig.json` beside
`plugin.json` that extends them (in `.gitignore`); after that,
`npx -p typescript tsc -p plugins/vero-diff` type-checks the module. Neither is
committed: the declarations belong to one Claude Code build.

The test kit runs with no fs, network or process. `tests/steps.test.ts` drives the
`$`-free code directly; `tests/pane.test.ts` draws the pane through the engine on
`terminal` and `desktop`, with hooks beneath the plugin standing in for the world
(`fakeWorld()`): `process.run` answers as `snapshot.sh` and git would. Three rules learned
writing it: an *op* beneath the plugin (`command.register`, `ui.open`, `session.id`,
`process.run`, ...) answers `{ value }`, an *event* (`session.start`, `session.end`)
answers its result; every `on(...)` comes before the test's first `$` call, so one world
per test (a loop of cases is a loop of tests); and `ui.scroll` cannot be observed - the kit lays nothing out, so a
key never resolves to an offset. Keep parsing and rules in `hooks/steps.ts`; add a case
for anything you fix; add a case to `tests/smoke.sh` for anything in `snapshot.sh`.

Live, in a scratch repository:

```bash
cd /some/test/repo
claude --plugin-dir /path/to/verodiff/plugins/vero-diff
```

A `--plugin-dir` folder is watched, so saving a plugin file reloads the module with no
restart, and a failing hook leaves a dim `vero-diff: ...` line in the transcript
(`claude --debug` for every occurrence). A `--plugin-dir` plugin shadows an installed one
of the same name for that session. The desktop app takes the same folder through
`CLAUDE_CODE_PLUGIN_DIRS` in `~/.claude/settings.json`'s `env`.

Check in that session: the pane starts closed and `/vero-diff` opens it, a prompt that
edits a file adds a step when the turn ends, `p`/`n`/`l`/`r` after `Ctrl+x Tab`, Hide
closes it, `claude --continue` brings it back only if it was open at exit, `/vero-diff
last` and `last 2`,
and `/vero-diff purge` last of all.

Manual snapshot invocation, useful for fixtures - the same environment the module sets:

```bash
export CLAUDE_PROJECT_DIR=$PWD VERODIFF_SESSION_ID=sess-A
VERODIFF_PROMPT="step 1" .../scripts/snapshot.sh pre
# ...edit files...
.../scripts/snapshot.sh post
.../scripts/snapshot.sh where          # the shadow repo's path
```

**Regression to always re-check after touching `snapshot.sh`:** the project's
`.git/objects` must gain no object (the smoke test's sorted-list comparison).

## Cutting a release

**Trigger.** The owner says "update version", "bump the version", "prepare a release" or
anything equivalent. Run the whole procedure; do not start it unprompted, and do not skip
steps because the change looks small.

### 1. Collect every change since the last release

```bash
# tags in this repo are plain `v<version>`, e.g. v0.1.1 - not the `vero-diff--v*` form
# that `claude plugin tag` produces. A pattern that matches nothing fails silently and
# quietly rebuilds a changelog for work already shipped, so keep these two in step.
LAST="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null)"
# no release tag yet? fall back to the commit that last set the version
[ -n "$LAST" ] || LAST="$(git log -1 --format=%H \
    -S'"version"' -- plugins/vero-diff/.claude-plugin/plugin.json)"

git log --no-merges --format='%h %s' "$LAST..HEAD"
git diff --stat "$LAST..HEAD"
git diff "$LAST..HEAD" -- plugins/vero-diff
```

Read the diff, not only the subjects. Commit messages here are one line by policy, so they
do not say what a user will actually notice. Weigh everything when judging the bump, but
keep CI, tests and internal refactors out of the user-facing notes.

### 2. Propose a number

Ordinary semver, from 1.0 on:

| What changed | Bump |
| :-- | :-- |
| a command, subcommand, key, tool or output format removed or renamed; snapshots an older release cannot read | major - `2.0.0` |
| a new command, subcommand, key, tool, or capability | minor - `1.1.0` |
| fixes, wording, docs, CI, tests only | patch - `1.0.1` |

### 3. Ask before editing anything

Put it to the owner with `AskUserQuestion`: the computed number first, the neighbouring
ones as alternatives, each labelled with why it fits. They may want a different number
entirely - their answer wins over the table above. Never bump without a reply.

### 4. Make the edits

- **`plugins/vero-diff/.claude-plugin/plugin.json`** - `version`. The only place a version
  has any effect, and the only file that *must* change. The catalog entry in VeroPlugins
  carries no version.
- **`plugins/vero-diff/CHANGELOG.md`** - a new `## <version> - <YYYY-MM-DD>` section at the
  top, in the house style: user-facing wording, grouped, never raw commit subjects.
- Anything the release makes untrue in `README.md`, `plugins/vero-diff/README.md` (keep
  those two byte-identical) or this file.
- Then run `tests/smoke.sh` and the three `claude plugin validate` commands, and report
  the result. Do not hand back a release that has not been checked.

### 5. Hand back - never execute

The working rules at the top still apply: no commit, no push, no tag. Stage the edits and
hand the owner three things.

1. The one-line commit message.
2. **Release notes** for the GitHub Release body, ready to paste: the changelog entry as a
   standalone note, opening with one sentence on why anyone should care.
3. The commands to run:

```bash
git add -A && git commit -m "VeroDiff <version>" && git push
git tag v<version> && git push origin v<version>
gh release create v<version> --title "VeroDiff <version>" --notes-file notes.md
```

### What a release actually is

A user's marketplace is VeroPlugins, whose entry for `vero-diff` is a `git-subdir`
source following this repository's **`main`** - `claude plugin marketplace add` has no
ref, tag or branch option. So pushing a bumped `version` to `main` **is** the release;
the tag and the GitHub Release only announce it, and the `v<version>` tag also runs
`release.yml`, which tells VeroPlugins' CI to re-check the entry (it needs the
`VEROPLUGINS_DISPATCH_TOKEN` secret in this repository). A pushed tag is *not* a GitHub Release either - the Releases page stays
empty until one is published on top of the tag, so `gh release create` (or **Publish
release**, not **Save draft**, in the web form) is a step of its own. Two consequences
worth remembering:

- a fix pushed to `main` without a version bump reaches nobody - the cache is keyed by the
  version string, at `~/.claude/plugins/cache/vero-plugins/vero-diff/<version>/`
- unfinished work sitting on `main` ships the moment the version changes, so keep it on a
  branch

Users update with `/plugin marketplace update vero-plugins` then
`/plugin update vero-diff@vero-plugins`, and a restart. Nothing auto-updates and
nothing notifies them, which is why the GitHub Release matters.

## Open ideas, not implemented

None at the moment.
