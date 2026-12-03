// Pure text work on git's output: no `$`, so the tests can drive it directly.

import type { FileDiff, Hunk, Step, StepSummary } from '../types'

export const MAX_HUNK_CHARS = 9000 // a Code element holds at most 10000
// What one file keeps of its diff, over every press of Show more. Past it, the pane says
// the rest is too long to show; `/vero-diff last` and git have it all.
export const MAX_FILE_CHARS = 200000

// The format `parseLog` reads, one snapshot per line, newest first: hash, parents, age,
// the submodules whose uncommitted work changed (snapshot.sh's `submodule-changed`
// trailers, split by \x1f), subject.
export const LOG_FORMAT = '--format=%H%x09%P%x09%ar%x09%(trailers:key=submodule-changed,valueonly,separator=%x1f)%x09%s'

// What every diff of a step runs with. The prefixes are named outright, so a person's own
// diff.noprefix or diff.mnemonicPrefix cannot change the headers `splitFiles` reads.
export const DIFF_OPTIONS = ['--no-color', '--no-ext-diff', '-M', '--src-prefix=a/', '--dst-prefix=b/'] as const

// The oldest snapshot `log` holds, by its parent: where an older history, cut off by
// `--max-count`, would go on. Empty when the log reaches back to the session's start.
export function parentOfOldest(log: string): string {
  const rows = log.split('\n').filter(Boolean)
  const parents = rows[rows.length - 1]?.split('\t')[1] ?? ''
  return parents.split(' ')[0] ?? ''
}

// Snapshot kinds never reach the person. A `post` is a turn, numbered from the start of
// the session so "turn 3" keeps its name as newer steps arrive. A `pre` with a parent is
// edits that happened outside a turn, between two of them: typically the person's own. The
// oldest snapshot has no parent, so its diff would be the whole tree - no edit, and on a
// big project a huge one - so it is no step at all, only the point turn 1 starts from.
// `turnsBefore` counts the turns older than the log reaches, so a session longer than one
// read keeps its numbers.
export function parseLog(log: string, turnsBefore = 0): Step[] {
  const rows = log
    .split('\n')
    .filter(Boolean)
    .map(line => {
      const [sha = '', parents = '', when = '', submodules = '', subject = ''] = line.split('\t')
      return { sha, parent: parents.split(' ')[0] ?? '', when, submodules: submodules.split('\x1f').filter(Boolean), subject: clean(subject) }
    })
  const turnOf = new Map<string, number>()
  let turn = turnsBefore
  for (const row of [...rows].reverse()) {
    if (row.subject.startsWith('[post] ')) turnOf.set(row.sha, ++turn)
  }

  return rows
    .filter(row => row.parent !== '')
    .map(row => {
      const turn = turnOf.get(row.sha)
      const step: Step = { sha: row.sha, parent: row.parent, when: row.when, title: row.subject || 'snapshot' }
      if (row.submodules.length > 0) step.submodules = row.submodules
      if (turn !== undefined) {
        step.turn = turn
        step.title = `turn ${turn}  "${row.subject.slice(7)}"`
      } else if (row.subject.startsWith('[pre] ')) {
        step.title = 'edits outside a turn'
      }
      return step
    })
}

// Code accepts tab and newline as its only control characters; the engine refuses the
// whole drawing over any other, C1 (U+0080-U+009F) included.
export const clean = (s: string) => s.replace(/[\u0000-\u0008\u000b-\u001f\u007f-\u009f]/g, '')

// What no one sees in a file name, or what breaks its line: every control character (a
// tab and a newline too: no file name holds one), every format character - bidi controls,
// zero-width characters among them - and line and paragraph separators. A name holding
// one is drawn with each as `<U+XXXX>`, and is never put in the prompt box or opened in
// the editor.
const HIDDEN = /[\p{Cc}\p{Cf}\u2028\u2029]/u
const HIDDEN_ALL = new RegExp(HIDDEN.source, 'gu')
export const hasHidden = (text: string) => HIDDEN.test(text)
export const shown = (text: string) => text.replace(HIDDEN_ALL, ch => `<U+${(ch.codePointAt(0) ?? 0).toString(16).toUpperCase().padStart(4, '0')}>`)

// A step's `git diff`, one entry per file, its hunks apart: each is drawn in a Code
// element of its own, which holds at most 10,000 characters.
export function splitFiles(diff: string): FileDiff[] {
  return diff
    .split(/^(?=diff --git )/m)
    .filter(chunk => chunk.startsWith('diff --git '))
    .map(chunk => {
      const path = pathOf(chunk)
      const at = chunk.indexOf('\n@@')
      const head = (at < 0 ? chunk : chunk.slice(0, at)).split('\n')
      const text = at < 0 ? '' : clean(chunk.slice(at + 1)).replace(/\n$/, '')
      // Counted before any cut, from the hunks alone: the `---`/`+++` header lines
      // come before the first `@@`, so a deleted line that reads `--x` still counts.
      let adds = 0
      let dels = 0
      for (const line of text.split('\n')) {
        if (line.startsWith('+')) adds++
        else if (line.startsWith('-')) dels++
      }
      const hunks: Hunk[] = []
      let size = 0
      let isCut = false
      for (const one of text === '' ? [] : text.split(/\n(?=@@ )/)) {
        if (size + Math.min(one.length, MAX_HUNK_CHARS) > MAX_FILE_CHARS && hunks.length > 0) {
          isCut = true
          break
        }
        const hunk = hunkOf(one)
        size += hunk.text.length
        hunks.push(hunk)
      }
      const file: FileDiff = { path, hunks, isCut, adds, dels }
      const renamed = head.find(line => line.startsWith('rename from '))
      if (renamed !== undefined) file.oldPath = unquote(renamed.slice('rename from '.length))
      if (head.some(line => line.startsWith('new file mode '))) file.status = 'added'
      else if (head.some(line => line.startsWith('deleted file mode '))) file.status = 'deleted'
      return file
    })
}

// One hunk, cut to fit a Code element if it must, with where it starts on either side.
function hunkOf(text: string): Hunk {
  const isCut = text.length > MAX_HUNK_CHARS
  const kept = isCut ? fitHunks(text, MAX_HUNK_CHARS) : text
  const header = /^@@ -(\d+)(?:,\d+)? \+(\d+)/.exec(kept)
  return { text: kept, isCut, oldStart: Number(header?.[1] ?? 0), newStart: Number(header?.[2] ?? 0) }
}

// How many of a file's hunks the pane draws after `pages` presses of Show more: each
// press adds about one Code element's worth, and there is always at least one hunk.
export function shownHunks(hunks: readonly Hunk[], pages: number): number {
  const budget = MAX_HUNK_CHARS * (pages + 1)
  let size = 0
  let count = 0
  for (const hunk of hunks) {
    if (count > 0 && size + hunk.text.length > budget) break
    size += hunk.text.length
    count++
  }
  return count
}

// What Ask about this puts in the prompt box: where the hunk is and which step made it,
// never the hunk itself - the model can read the file or call turn_diff. Lines count in
// the file as the step left it: from the first added line to the last, or, when the hunk
// only removes, the line the removal sits before.
export function askAbout(file: FileDiff, hunk: Hunk, step: Step): string {
  const when = step.turn === undefined ? 'outside a turn' : `in turn ${step.turn}`
  if (file.status === 'deleted') return `About ${file.path} (deleted ${when}): `
  let line = hunk.newStart
  let first = 0
  let last = 0
  let removedAt = 0
  for (const row of hunk.text.split('\n').slice(1)) {
    if (row.startsWith('+')) {
      if (first === 0) first = line
      last = line
      line++
    } else if (row.startsWith('-')) {
      if (removedAt === 0) removedAt = line
    } else if (!row.startsWith('\\')) {
      line++
    }
  }
  if (first === 0) return `About ${file.path} near line ${Math.max(removedAt, 1)} (lines removed ${when}): `
  const lines = first === last ? `line ${first}` : `lines ${first}\u2013${last}`
  return `About ${file.path} ${lines} (changed ${when}): `
}

// The line Edit opens a hunk at, in the file as it is now: its first added line, or for
// a hunk of removals only, where its new side starts. Never below 1.
export function editLine(hunk: Hunk): number {
  let line = hunk.newStart
  for (const row of hunk.text.split('\n').slice(1)) {
    if (row.startsWith('+')) return Math.max(line, 1)
    if (!row.startsWith('-') && !row.startsWith('\\')) line++
  }
  return Math.max(hunk.newStart, 1)
}

// Whether `/name` is the plugin `plugin`'s command, from what `$.command.list()` reports:
// one of that name is listed, and every one of that name is that plugin's own.
export type ListedCommand = { name: string; source: string; plugin?: string }
export function isCommandOf(commands: readonly ListedCommand[], name: string, plugin: string): boolean {
  const named = commands.filter(command => command.name === name)
  return named.length > 0 && named.every(command => command.source === 'plugin' && command.plugin === plugin)
}

// A file's path, from the lines git writes above its first hunk. Not from the
// `diff --git a/X b/Y` header alone: a path holding ` b/` splits it in the wrong place.
// `rename to`/`copy to` name the new path bare; `+++ b/X` (or `--- a/X` for a deletion)
// name it with a prefix and, when it holds a space, a trailing tab. Only a file with
// neither - a mode change, a binary added or removed - leaves the header, whose two
// halves are then the same path.
function pathOf(chunk: string): string {
  const at = chunk.indexOf('\n@@')
  const lines = (at < 0 ? chunk : chunk.slice(0, at)).split('\n')
  const after = (prefix: string) => {
    const line = lines.find(l => l.startsWith(prefix))
    return line === undefined ? undefined : unquote(line.slice(prefix.length).replace(/\t$/, ''))
  }
  const moved = after('rename to ') ?? after('copy to ')
  if (moved !== undefined) return moved
  const added = after('+++ ')
  if (added !== undefined && added.startsWith('b/')) return added.slice(2)
  const removed = after('--- ')
  if (removed !== undefined && removed.startsWith('a/')) return removed.slice(2)

  const pair = (lines[0] ?? '').slice('diff --git '.length)
  const quoted = /^("(?:[^"\\]|\\.)*")/.exec(pair)
  if (quoted?.[1] !== undefined) return unquote(quoted[1]).replace(/^a\//, '')
  const half = (pair.length - 5) / 2
  const path = pair.slice(2, 2 + half)
  if (Number.isInteger(half) && pair.startsWith('a/') && pair.slice(2 + half) === ` b/${path}`) return path
  return pair.replace(/^a\/.* b\//, '')
}

// git writes a path holding a quote, a backslash or a control character C-style, in
// double quotes, with escapes and octal bytes: "a/q\"t.txt", "b/\303\251.txt". Anything
// else comes back as it is.
const ESCAPES: Record<string, string> = { a: '07', b: '08', t: '09', n: '0A', v: '0B', f: '0C', r: '0D' }
export function unquote(text: string): string {
  if (text.length < 2 || !text.startsWith('"') || !text.endsWith('"')) return text
  const body = text.slice(1, -1)
  let encoded = ''
  // a lone surrogate makes encodeURIComponent throw, invalid UTF-8 decodeURIComponent
  try {
    for (let i = 0; i < body.length; i++) {
      if (body[i] !== '\\') {
        const ch = String.fromCodePoint(body.codePointAt(i) ?? 0)
        encoded += encodeURIComponent(ch)
        i += ch.length - 1
        continue
      }
      const octal = /^[0-7]{3}/.exec(body.slice(i + 1))
      if (octal) {
        encoded += `%${parseInt(octal[0], 8).toString(16).padStart(2, '0')}`
        i += 3
        continue
      }
      const next = body[++i] ?? ''
      encoded += ESCAPES[next] !== undefined ? `%${ESCAPES[next]}` : encodeURIComponent(next)
    }
    return decodeURIComponent(encoded)
  } catch {
    return text
  }
}

// Cuts hunks to `limit` characters so that they still parse. Code reads its source as
// hunks only while every `@@ -a,b +c,d @@` header matches the lines under it: a diff cut
// mid-hunk is drawn as plain text, its colouring and syntax highlighting gone. So keep
// whole hunks while they fit, and when not even the first one does, keep the lines of it
// that fit and rewrite its header to count exactly those.
export function fitHunks(hunks: string, limit: number): string {
  if (hunks.length <= limit) return hunks
  const starts = [...hunks.matchAll(/^@@ /gm)].map(match => match.index ?? 0)
  const whole = starts.filter(start => start > 0 && start - 1 <= limit).pop()
  if (whole !== undefined) return hunks.slice(0, whole - 1)

  const lines = hunks.split('\n')
  const header = /^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@(.*)$/.exec(lines[0] ?? '')
  if (!header) return hunks.slice(0, hunks.lastIndexOf('\n', limit))
  const kept: string[] = []
  let size = (lines[0] ?? '').length + 40 // room for the rewritten header
  let olds = 0
  let news = 0
  for (const line of lines.slice(1)) {
    if (line.startsWith('@@') || size + line.length + 1 > limit) break
    kept.push(line)
    size += line.length + 1
    if (line.startsWith('-')) olds++
    else if (line.startsWith('+')) news++
    else if (!line.startsWith('\\')) {
      olds++
      news++
    }
  }
  const [, oldStart, newStart, rest] = header
  return [`@@ -${oldStart},${olds} +${newStart},${news} @@${rest}`, ...kept].join('\n')
}

// A diff of a markdown file holds code fences of its own: outlast the longest run.
export function fenceFor(text: string): string {
  const longest = Math.max(2, ...(text.match(/`+/g) ?? []).map(run => run.length))
  return '`'.repeat(longest + 1)
}

// A file name as inline code in markdown: hidden characters drawn as `<U+XXXX>`, and a
// run of backticks longer than any inside it, so no name can end the span early; spaced
// from a name that starts or ends with a backtick or a space, which markdown would eat.
export function codeSpan(path: string): string {
  const name = shown(path)
  const tick = '`'.repeat(Math.max(0, ...(name.match(/`+/g) ?? []).map(run => run.length)) + 1)
  const pad = /^[` ]|[` ]$/.test(name) ? ' ' : ''
  return `${tick}${pad}${name}${pad}${tick}`
}

// Purge deletes only a path shaped the way snapshot.sh names a shadow repository,
// <cache>/<project>-<key>.git under some absolute directory - never `/`, a relative
// path, or what an empty variable would leave. The caller also checks it is a bare repo.
export const isShadowPath = (path: string) => /^(?:\/|[A-Za-z]:\/)[^\n]*[^/\n]\/[^/\n]+-[0-9a-f]+\.git$/.test(path)

// What a step says of a submodule that changed: its own work is not in any snapshot.
export const submoduleNote = (path: string) => `Changes inside submodule ${path} are not shown.`

// The band above the prompt: the newest step at a glance, for when the pane is closed or
// narrow - `turn 3 · 2 files · +5 −1`, drawn with its own colours.
export function stepSummary(step: Step | undefined, files: readonly FileDiff[]): StepSummary | undefined {
  if (!step) return undefined
  const subs = step.submodules?.length ?? 0
  const counts = [
    ...(files.length > 0 || subs === 0 ? [files.length === 1 ? '1 file' : `${files.length} files`] : []),
    ...(subs > 0 ? [subs === 1 ? '1 submodule' : `${subs} submodules`] : []),
  ]
  return {
    what: step.turn === undefined ? 'edits outside a turn' : `turn ${step.turn}`,
    count: counts.join(' + '),
    adds: files.reduce((sum, file) => sum + file.adds, 0),
    dels: files.reduce((sum, file) => sum + file.dels, 0),
  }
}

// A prompt as a step's title: one line, at most `limit` characters - characters, not
// bytes, so a Cyrillic or emoji prompt is never cut through the middle of one (which is
// how `cut -c` in bash, counting bytes, used to leave a stray `Ñ` behind).
export function promptLabel(text: string, limit = 100): string {
  const line = text.replace(/[\p{Cc}\u2028\u2029]+/gu, ' ').trim()
  return [...line].slice(0, limit).join('')
}

// The highlighter language for a file, named outright rather than left to `path`. It was
// added to find out why the desktop app drew diffs with no syntax colours: it did not
// help - the desktop colours a diff by added and removed lines only, while the terminal
// highlights its tokens either way. Kept, as harmless and explicit. Unknown extensions
// name nothing, and `path` still has its say.
const LANGUAGES: Record<string, string> = {
  ts: 'typescript', tsx: 'typescript', mts: 'typescript', cts: 'typescript',
  js: 'javascript', jsx: 'javascript', mjs: 'javascript', cjs: 'javascript',
  json: 'json', md: 'markdown', sh: 'bash', bash: 'bash', zsh: 'bash',
  py: 'python', rb: 'ruby', go: 'go', rs: 'rust', java: 'java', kt: 'kotlin',
  cs: 'csharp', c: 'c', h: 'c', cpp: 'cpp', cc: 'cpp', hpp: 'cpp', swift: 'swift',
  php: 'php', css: 'css', scss: 'scss', html: 'html', xml: 'xml', sql: 'sql',
  yml: 'yaml', yaml: 'yaml', toml: 'toml',
}

export function languageOf(path: string): string | undefined {
  const name = path.slice(path.lastIndexOf('/') + 1).toLowerCase()
  const dot = name.lastIndexOf('.')
  return dot > 0 ? LANGUAGES[name.slice(dot + 1)] : undefined
}

// When another session last changed this working tree, as HH:MM local time, read from
// `git for-each-ref --format='%(committerdate:unix) %(refname)' refs/verodiff/session`:
// the newest snapshot of any session but `own` taken within `windowSec` of `nowSec`. `own`
// is this session's id and the ids a /clear ended in this process: the conversation
// cleared away is no other session. A snapshot is made only when the tree moved, so a
// recent one means recent edits - which show up in this session's diffs too. '' when
// there is none.
export function otherSessionAt(refs: string, own: readonly string[], nowSec: number, windowSec = 15 * 60): string {
  let newest = 0
  for (const line of refs.split('\n')) {
    const [when = '', ref = ''] = line.split(' ')
    const at = Number(when)
    if (own.some(sid => ref === `refs/verodiff/session/${sid}`) || !Number.isFinite(at)) continue
    if (nowSec - at <= windowSec && at > newest) newest = at
  }
  if (newest === 0) return ''
  const time = new Date(newest * 1000)
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${pad(time.getHours())}:${pad(time.getMinutes())}`
}
