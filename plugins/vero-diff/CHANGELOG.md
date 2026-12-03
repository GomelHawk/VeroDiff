# Changelog

## 1.4.2 - 2026-12-03

### New

- **Your own changes between requests.** **Refresh** shows what you changed yourself since
  the last request - an edit by hand, a file you reverted - as **since the last turn (your
  own changes)**. It is not a request: it has no Revert, and Claude is not shown it.

### Fixed

- A reverted file stays marked `↺ reverted` when you look at another request and come back.

## 1.4.1 - 2026-12-03

### Fixed

- **Works in Claude Code on Windows, the desktop app included.** VeroDiff runs its
  script, and git, inside the Git Bash that Claude Code uses, where it used to ask Windows
  for `bash` and could be handed the one that starts WSL - the panel then said `Not a git
  repository.` in every project. Git for Windows must be installed.
- When bash cannot run the script, the panel says so (`VeroDiff could not run its script.
  It needs bash; on Windows that is Git for Windows.`) instead of `Not a git repository.`

## 1.4.0 - 2026-12-02

### New

- **Watch a request as it happens.** While Claude works, the panel shows what the request
  has changed so far as **current turn (in progress)**, marked temporary, and follows each
  edit. When Claude finishes, the finished request takes its place. It is never reverted,
  counted or printed by `/vero-diff last`, and a request that has changed nothing yet
  adds nothing.
- **Edit a change.** With VeroScritto installed, `[ Edit ]` beside **Ask about this** opens
  the file in VeroScritto's editor at that change.

### Changed

- A new session starts with the panel closed until you press **Show diff** or type `/vero-diff`; a continued session opens it again if it was open when that session ended.
- A copy installed from somewhere else offers to remove the marketplace it came from only
  when that marketplace holds Vero plugins only.

### Fixed

- A /clear no longer shows the cleared conversation as another session.
- **No git runs inside a submodule or a repository nested in your project.** A change
  inside one is still named, and now a change to a file that repository ignores counts
  too.
- **The saved history is written readable by you alone.** A revert still writes your
  file with your usual permissions.
- **A snapshot interrupted mid-way no longer stops the session's later ones.**
- **`/vero-diff last` and the `turn_diff` tool leave out the files your permission rules
  keep Claude from reading**, and say how many were left out. The panel still shows them
  to you.
- **A file whose name holds a line break no longer stops a snapshot** when it is meant to
  go through a git filter that is not set up.
- **A file name holding a control character no longer stops the panel from drawing.**
- A changed file, a file name or a prompt holding a terminal control code no longer stops
  the panel from drawing.
- A file name holding hidden characters - a line break, a text-direction mark - is shown
  with each one as `<U+...>`, and is never put into your prompt or opened in the editor.
- `/vero-diff last` keeps a file name holding backticks inside its own block.
- `[ Edit ]` is offered only while `/vero-scritto` is VeroScritto's own command.
- A `/vero-diff` command that fails answers in one line.
- **`uninstall.sh --purge` with no terminal to ask on deletes nothing** unless `-y` is
  given.
- `uninstall.sh --purge` leaves a bare repository it did not make, even one named like a
  history folder in a shared `VERODIFF_DIR`, and names it.
- A request's changes stay in their own step when Claude Code cannot save the panel's
  open-or-closed state.
- A settings line naming a copy that is not installed no longer pauses the plugin.
- A session, a turn and `/clear` go on even when Claude Code cannot save the plugin's
  state; `/vero-diff` is always there.
- A button that cannot do its work says so in a toast; a panel that cannot be drawn and
  a `turn_diff` call that fails say so in one line, the panel with **Refresh** under it.

## 1.3.1 - 2026-10-20

### Changed

- **The move row has four buttons.** After the old copy is removed, a fourth button
  removes the marketplace it came from, so nothing of it stays behind. A copy from
  VeroPlugins that finds an older copy of itself offers the same two removals.
- **Copies installed before VeroPlugins receive this release too**, and show the move row.

## 1.3.0 - 2026-10-19

VeroDiff now comes from VeroPlugins, the one place every Vero plugin is installed from.

### Changed

- **Install from VeroPlugins.** `/plugin marketplace add GomelHawk/VeroPlugins`, then
  `/plugin install vero-diff@vero-plugins`. Updates come the same way:
  `/plugin marketplace update vero-plugins`, `/plugin update vero-diff@vero-plugins`.
- **A copy installed from anywhere else pauses.** It takes no snapshots and opens no
  panel; instead, a row above the prompt holds three buttons that put the move commands
  into the prompt box, one Enter each. Your history of changes is kept through the move.
- **Two copies never act at once.** A copy from VeroPlugins that finds an older copy of
  itself still enabled pauses too, and offers one button that removes the old one.

### Improved

- **Other plugins' rows stay visible** under VeroDiff's row above the prompt.
- **The `⚠` warning sign** no longer swallows the space after it in the terminal.

## 1.2.0 - 2026-10-12

Act on what a turn did, right from its diff: undo it, or ask Claude about it.

### New

- **Revert a file.** A **Revert** button beside each file of the newest step puts that file
  back as it was before the turn, after asking *Revert to before this turn?* **Yes** /
  **No**. A file the turn created is deleted, a renamed one gets its old name back. It
  catches edits made through any tool, shell commands included.
- **Revert all files of this turn**, after the last file: every file at once, all or
  nothing. If even one of them was edited since, none is touched and the pane names the
  file that stopped it, so a turn is never left half undone.
- **Safe by design.** Revert is offered on the newest step only and never while a turn is
  running, and a file edited after the turn - by you or by Claude - is left alone and
  marked `changed since - not reverted`. A revert is recorded like any other edit, as
  `edits outside a turn`, so it can be reviewed and reverted in turn.
- **Ask about this.** A button under every hunk adds where it is to your prompt -
  `About src/fetch.ts lines 11–14 (changed in turn 7): ` - for you to finish with a
  question. Nothing is sent until you press enter.
- **Show more.** A long file is drawn a screenful at a time; **Show more** draws the next
  hunks instead of the diff stopping at about 9,000 characters.
- **Another session in the same folder is named.** When another session has changed this
  working tree in the last 15 minutes, the pane and the row above the prompt say so - the
  reason a turn shows edits nobody asked for.

### Improved

- Claude's `turn_diff` tool describes steps and their limits more precisely, and
  `/vero-diff` lists `band` among its subcommands.

## 1.1.2 - 2026-10-06

Snapshots you can trust in more projects: fixes from a full outside review
(GomelHawk/VeroDiff#2).

### Fixed

- **A file git cannot read no longer costs the turn.** One unreadable file used to drop a
  turn's edits - or, in a new session, show turn 1 as the entire project. It is now left
  out, and the rest of the turn is recorded.
- **Files you keep private stay private.** `.git/info/exclude` and `.git/info/attributes`
  are honoured like `.gitignore`, and clean filters from your repository's config - an
  `include.path` or a worktree's config included - run, so git-crypt and transcrypt files
  are stored encrypted. A file whose filter is named but defined nowhere is left out
  rather than stored as it sits on disk.
- **Edits inside a submodule are no longer invisible.** A turn that changed uncommitted
  work in a submodule (or any repository nested in the project) is a step that says
  `Changes inside submodule libs/ui are not shown.` - in the pane, in the row above the
  prompt and in `/vero-diff last`.
- **File names are right** for paths holding ` b/`, for non-ASCII names, and with your own
  `diff.noprefix` set.
- **Turn numbers hold in long sessions**: past 200 snapshots they no longer shift.
- **A turn begun with an empty prompt** no longer borrows the previous turn's title.
- **Nothing reaches your project's `.git`** even when Claude Code was started with git
  variables such as `GIT_OBJECT_DIRECTORY` set.
- **Snapshots take less disk**: they are packed as they pile up, and leftover session files
  are cleared with the daily prune.
- The pane no longer shows a new step's title over the previous step's files while it
  reloads.

### Install and uninstall scripts

- `./install.sh --scope project DIR` installs for everyone who works in `DIR`, declaring
  the GitHub marketplace rather than your clone's path; `--scope local DIR` does it for
  you alone. `--scope project` without a directory used to write into the clone itself.
- `./uninstall.sh --purge` deletes only the snapshot stores VeroDiff made, after listing
  them and asking (`-y` skips the question) - never anything else in `VERODIFF_DIR`. It
  also takes `--scope`, and reports what it could not remove.

### Requirements

- git 2.22 or newer.

## 1.1.1 - 2026-10-06

The newest step now has a row of its own above the prompt, and the pane is one click away.

- **A summary row above the prompt** replaces 1.1.0's status line, which Claude Code drew
  as a warning (`⚠`) with the plugin's name twice. The row reads
  `VeroDiff turn 3 · 2 files · +5 −1`, in colour.
- **Show diff** in that row brings the pane back after you closed it - no need to type
  `/vero-diff`.
- **The row can go away completely**: its **×** removes it, in this and later sessions,
  and `/vero-diff band` brings it back.
- **Clicking a file name in the desktop app jumps to that file**, as it already did in
  the terminal. If a jump is ever refused, the pane now says why in a short message
  instead of doing nothing.

## 1.1.0 - 2026-10-06

Find your way around a turn faster, and let Claude read its own diffs.

### New

- **A list of the files a step touched**, with `+`/`−` counts, at the top of every
  step with more than one file. Click a name to jump to its diff; **↑ Files** at the end
  of each diff takes you back up.
- **Fold a file once you have read it.** Click its name above the diff: it closes to one
  line and gets a `✓` in the list, so after an interruption you see what is left. Folds
  last while you stay on the step; another step or a new turn clears them.
- **A status line** under the prompt - `VeroDiff: turn 3 · 2 files · +5 −1` - so the
  last turn is visible even with the pane closed.
- **Claude can look up a turn's diff by itself** through a new tool, `turn_diff`: ask
  "what did you change two turns ago?".
- **Old snapshots clear themselves.** Once a day, sessions untouched for 30 days are
  dropped; `/vero-diff purge` still clears a project at once.

### Fixed

- A long file's diff keeps its colours and syntax highlighting: it used to be cut in the
  middle of a hunk, which made the pane draw it as plain text.
- A step's title no longer ends in a stray `Ñ` when the prompt is in Cyrillic or any
  other non-Latin script.
- After `/clear` the pane no longer keeps showing the previous conversation's steps.
- If the end of a turn was ever missed, snapshots no longer stop for the rest of the
  session.
- The pane no longer flashes "No changes in this step." while it reloads.

### Changed

- `jq` and `python3` are no longer used: step titles are labelled on every machine.

## 1.0.0 - 2026-10-05

VeroDiff now lives inside Claude Code: each turn's diff is drawn in a native side pane,
in the terminal and in the desktop app's Code tab alike.

### New

- **A built-in pane.** A sidebar beside the transcript in the terminal, a panel in the
  desktop app - no separate terminal window, split or tty needed. It names each step after
  the prompt that produced it and shows every changed file with its highlighted diff.
- **It follows you.** When a turn ends the pane moves to it by itself. **Older**,
  **Newer**, **Latest** and **Refresh** walk the steps, by mouse or with `p`, `n`, `l`,
  `r` once the pane has the focus.
- **It remembers being closed.** Close it - with **Hide** (`h`) in the terminal, or the
  desktop app's own close button - and it stays closed in later sessions until you run
  `/vero-diff`.
- **One command:** `/vero-diff` opens the pane, `/vero-diff last [N]` prints a step's
  summary and full diff into the chat - where Claude can read it too - and
  `/vero-diff purge` deletes this project's snapshots.

### Changed

- The session's first snapshot is no longer listed as a "session baseline" step. Its diff
  was the entire project - no edit, and on a large repository a very large one. It is
  still taken, as the point the first turn is measured from.
- Snapshots are taken when a turn starts and when it ends, by the plugin's hooks module
  rather than by two command hooks, so `/hooks` no longer lists VeroDiff. A turn you
  interrupt now ends a step of its own.
- Organization distribution through claude.ai works as shipped: there is no top-level
  `bin/` any more.

### Removed

- `/vero-diff:steps`, `/vero-diff:lastdiff` and `/vero-diff:purge` - use `/vero-diff`,
  `/vero-diff last [N]` and `/vero-diff purge`.
- The `verodiff` command and its full-screen terminal viewer, the external panes it opened
  in tmux, Windows Terminal, WezTerm and kitty, and `VERODIFF_PANE_SIZE`.
  `./uninstall.sh --purge` still deletes every project's snapshots.

Snapshots taken by 0.1.x stay where they were, in the same format; `VERODIFF_DIR` still
sets where they live. Requires a Claude Code release that runs plugin hooks modules.

## 0.1.1 - 2026-09-18

Repairs a failure that made the viewer unusable on macOS.

- **The viewer works on macOS again.** It used `mapfile`, which needs bash 4, while macOS
  ships bash 3.2 as `/bin/bash`. `verodiff` died with `mapfile: command not found`, so the
  step list, every diff and the pane all came back empty.
- **Arrow keys work on bash 3.2 too.** The escape sequence behind them was read with a
  fractional `read -t` timeout, also bash 4 only, which silently killed the keys rather
  than reporting anything.
- The viewer no longer carries on in the wrong directory when it cannot enter the
  repository root.
- Clearer README: installing and updating are now numbered, one-command-at-a-time steps
  showing the output to expect after each, and there is a troubleshooting table and a
  section explaining how updates reach you.

## 0.1.0 - 2026-09-17

First release.

- Snapshots the working tree on `UserPromptSubmit` and `Stop`, so the diff of a turn is
  `git diff` between two snapshots
- Snapshots live in a shadow repository outside the project: nothing is ever written to
  your `.git`, and `.gitignore` is still honoured
- Per-session ref, index and label files, so concurrent terminals don't share a step
  history
- `/vero-diff:steps` opens a side pane, `/vero-diff:lastdiff [N]` prints a turn's summary
  and full diff into the chat, `/vero-diff:purge` clears this project's snapshots
- Full-screen viewer: `j`/`k` scroll, `space`/`b` page, `g`/`G` ends, `n`/`p` walk steps
  without leaving the diff, `r` reloads, `q` quits. Runs on the alternate screen, uses
  `delta` when it is installed, and picks up new turns while you sit on the newest step
- Steps read as turns - numbered from the start of the session, listing the files each one
  touched - rather than as raw snapshots
- Side panes in tmux, Windows Terminal (including WSL, through `wsl.exe`), WezTerm and
  kitty, with a separate window as a fallback. Only one viewer runs per project; asking
  for another reuses the open one
- `VERODIFF_DIR` sets where snapshots live, `VERODIFF_PANE_SIZE` how wide the pane opens
