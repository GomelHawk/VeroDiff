// The source check every Vero plugin carries, byte for byte (the canonical copy lives in
// VeroPlugins/shared/hooks/source-check.ts; each plugin's hooks/source-check.ts is a copy, and
// VeroPlugins' CI fails when any copy differs). Pure TypeScript: no `$`, no plugin
// constants - the plugin's names are passed in.
//
// A Vero plugin works only when installed from the vero-plugins marketplace, or loaded
// as a development copy (--plugin-dir, CLAUDE_CODE_PLUGIN_DIRS, claude plugin test). A
// copy from any other marketplace is "foreign": it stops, and shows the person the
// commands that move it. There is no opt-out, by the owner's decision.
//
// The engine loads one hooks module per plugin name: of two enabled copies, the one whose
// `enabledPlugins` key comes first (a managed scope before all) runs and the other is
// skipped. So while an old copy is enabled, the old copy is the one that shows the move;
// the home copy's `legacyCopies` check covers the other order only.

export const HOME_MARKETPLACE = 'vero-plugins'
export const HOME_REPO = 'GomelHawk/VeroPlugins'

export type Source =
  | { kind: 'home' } // installed from vero-plugins: work normally
  | { kind: 'dev' } // --plugin-dir / CLAUDE_CODE_PLUGIN_DIRS / plugin test: work normally
  | { kind: 'foreign'; marketplace: string } // installed from anywhere else: stop

// Where Claude Code keeps a plugin's enable flag: one settings file per scope, read with
// `$.settings.read({ source })`.
export type Scope = 'user' | 'project' | 'local'

// One scope's settings as `$.settings.read` gives them: the parsed object, or whatever
// a failed read left (`undefined`).
export type ScopeSettings = { scope: Scope; settings: unknown }

// Another enabled copy of the same plugin, from another marketplace.
export type LegacyCopy = { marketplace: string; scope: Scope }

// The marketplace an installed copy came from, read off its root:
// `<config dir>/plugins/cache/<marketplace>/<plugin>/<version>`. Only the `plugins/cache`
// segment pair is matched - the config dir moves with CLAUDE_CONFIG_DIR - and both
// separators count, so Windows roots work. `undefined` for a root with no such segment.
export function marketplaceOf(root: string): string | undefined {
  return cachePair(root)?.rest[0]
}

// The `plugins/cache` pair of a root, with what stands before it and the segments after.
// A config dir may itself lie under folders named plugins/cache, so the pair followed by
// exactly `<marketplace>/<plugin>/<version>` is the one; the first, where none is.
function cachePair(root: string): { head: string; rest: string[] } | undefined {
  const pair = /(^|[\\/])plugins[\\/]+cache(?=[\\/]|$)/g
  let first: { head: string; rest: string[] } | undefined
  let exact: { head: string; rest: string[] } | undefined
  for (let m = pair.exec(root); m !== null; m = pair.exec(root)) {
    const rest = root.slice(m.index + m[0].length).split(/[\\/]+/).filter(segment => segment !== '')
    const found = { head: root.slice(0, m.index), rest }
    first ??= found
    if (rest.length === 3) exact = found
  }
  return exact ?? first
}

// Where an installed copy of `plugin` from `marketplace` lives, beside this copy's own:
// `<config dir>/plugins/cache/<marketplace>/<plugin>`, written with the root's separator.
// `undefined` for a root with no `plugins/cache` segment, or names that are no names. A
// settings file can name a copy that was never installed - a project's can, in a cloned
// repository - so a plugin counts an old copy only when this folder exists.
export function cacheDirOf(root: string, marketplace: string, plugin: string): string | undefined {
  if (!isMarketplaceName(marketplace) || !isMarketplaceName(plugin)) return undefined
  const pair = cachePair(root)
  if (pair === undefined) return undefined
  const sep = root.includes('\\') && !root.includes('/') ? '\\' : '/'
  const head = pair.head.replace(/[\\/]+$/, '')
  return [head, 'plugins', 'cache', marketplace, plugin].join(sep)
}

// The source of this copy. Provenance - the engine's `<name>@<marketplace>` for the loaded
// plugin, `<name>@inline` for a --plugin-dir copy - wins when given; the root decides
// otherwise.
export function sourceOf(root: string, provenance?: string): Source {
  const at = provenance?.lastIndexOf('@') ?? -1
  if (provenance !== undefined && at > 0 && at < provenance.length - 1) {
    const marketplace = provenance.slice(at + 1)
    if (marketplace === HOME_MARKETPLACE) return { kind: 'home' }
    if (marketplace === 'inline') return { kind: 'dev' }
    return { kind: 'foreign', marketplace }
  }
  const marketplace = marketplaceOf(root)
  if (marketplace === undefined) return { kind: 'dev' }
  if (marketplace === HOME_MARKETPLACE) return { kind: 'home' }
  return { kind: 'foreign', marketplace }
}

// A marketplace's name as Claude Code writes it: letters, digits, dot, underscore and
// hyphen. A name read from a settings file is used in a command only when it is one.
export function isMarketplaceName(name: string): boolean {
  return name.length <= 64 && /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(name)
}

// The catalog's name as a file system may spell it: another case, or with dots at its end,
// names the same folder on Windows and macOS. Such a key in a settings file is this copy's
// own marketplace, never an old copy and never one to remove.
export function isHomeName(name: string): boolean {
  return name.toLowerCase().replace(/[. ]+$/, '') === HOME_MARKETPLACE
}

// A marketplace that holds Vero plugins only - its name starts with `vero` - is the one
// kind a move offers to remove whole. Any other may hold plugins the person uses.
export function isVeroMarketplace(name: string): boolean {
  return isMarketplaceName(name) && !isHomeName(name) && /^vero/i.test(name)
}

// The commands that move a foreign copy, in the order the person runs them. The new copy
// runs once the third has removed this one and Claude Code has restarted; for a
// marketplace of Vero plugins a fourth removes it, so nothing of it stays behind.
export function moveSteps(plugin: string, from: string): string[] {
  const steps = [`/plugin marketplace add ${HOME_REPO}`, `/plugin install ${plugin}@${HOME_MARKETPLACE}`]
  if (isMarketplaceName(from)) steps.push(`/plugin uninstall ${plugin}@${from}`)
  if (isVeroMarketplace(from)) steps.push(`/plugin marketplace remove ${from}`)
  return steps
}

// The commands that remove an old copy found enabled in the settings and, when it is a
// marketplace of Vero plugins, that marketplace. A copy enabled at project or local scope
// must be removed at that scope, in that project; the marketplace is removed from every
// scope.
export function removeSteps(plugin: string, copy: LegacyCopy): string[] {
  const scope = copy.scope === 'user' ? '' : ` --scope ${copy.scope}`
  const steps = [`/plugin uninstall ${plugin}@${copy.marketplace}${scope}`]
  if (isVeroMarketplace(copy.marketplace)) steps.push(`/plugin marketplace remove ${copy.marketplace}`)
  return steps
}

// The band's buttons, in `moveSteps` / `removeSteps` order, and the note after them. Keys
// are the plugin's own; these are the labels every plugin draws.
export const MOVE_LABELS = ['1 ↓ Add VeroPlugins', '2 ↓ Install from VeroPlugins', '3 ↓ Remove this copy', '4 ↓ Remove the old marketplace'] as const
export const REMOVE_LABELS = ['1 ↓ Remove the old copy', '2 ↓ Remove the old marketplace'] as const
export const RESTART_NOTE = 'then restart Claude Code'

// The question a button asks before replacing a draft in the prompt box, and its answers.
export const REPLACE_QUESTION = 'Replace your draft?'
export const REPLACE_YES = 'Replace'
export const REPLACE_NO = 'Cancel'

// The toast when the prompt box refused the fill (a dialog is open).
export function fillRefusedToast(displayName: string): string {
  return `${displayName}: close the dialog and press the button again.`
}

// The one toast a home copy paused by an old copy shows, at session start.
export function legacyToast(displayName: string, copy: LegacyCopy): string {
  return `${displayName} is paused: an old copy from ${copy.marketplace} is still installed. See the band above the prompt.`
}

// The stopped band's first line (the buttons below it fill `moveSteps`).
export function stoppedBand(displayName: string, from: string): string {
  return `⛔ ${displayName} is paused - it was installed from ${from}. Vero plugins install only from VeroPlugins.`
}

// The band of a home copy that found an old copy of itself still enabled.
export function legacyBand(displayName: string, copy: LegacyCopy): string {
  return `⛔ ${displayName} is paused - an old copy from ${copy.marketplace} is still installed. Remove it, then restart.`
}

// The one toast a stopped copy shows, at session start.
export function stoppedToast(displayName: string, from: string): string {
  return `${displayName} is paused: installed from ${from}. See the band above the prompt to move it to VeroPlugins.`
}

// The stopped message: the command's answer, the tool's deny, the README's text. `keeps`
// names the data the move leaves in place ("VeroDiff's snapshot history lives in
// ~/.cache/verodiff"); a plugin with nothing to keep passes nothing.
export function stoppedMarkdown(displayName: string, plugin: string, from: string, keeps?: string): string {
  const steps = moveSteps(plugin, from)
    .map(step => `    ${step}`)
    .join('\n')
  const kept = keeps ? `\n\nYour data is kept (${keeps}).` : ''
  return (
    `**${displayName} is paused.** It was installed from \`${from}\`; Vero plugins are\n` +
    `installed only from VeroPlugins. Run these in Claude Code, then restart it:\n\n` +
    `${steps}${kept}`
  )
}

// The message of a home copy paused by an old copy of itself.
export function legacyMarkdown(displayName: string, plugin: string, copy: LegacyCopy): string {
  const steps = removeSteps(plugin, copy)
    .map(step => `    ${step}`)
    .join('\n')
  return (
    `**${displayName} is paused.** An old copy from \`${copy.marketplace}\` is still installed, and two\n` +
    `copies must never act together. Run these in Claude Code, then restart it:\n\n` +
    steps
  )
}

// Other enabled copies of `plugin` in the settings Claude Code keeps: every
// `enabledPlugins` key `<plugin>@<marketplace>` set to true, where the marketplace is not
// vero-plugins. A scope with no settings, settings that are not an object, a `false`
// entry, another plugin, a marketplace that is no marketplace's name (`isMarketplaceName`)
// and the vero-plugins key itself all count for nothing. One
// entry per marketplace and scope, in the order given.
export function legacyCopies(plugin: string, sources: readonly ScopeSettings[]): LegacyCopy[] {
  const found: LegacyCopy[] = []
  for (const { scope, settings } of sources) {
    if (settings === null || typeof settings !== 'object') continue
    const enabled = (settings as { enabledPlugins?: unknown }).enabledPlugins
    if (enabled === null || typeof enabled !== 'object') continue
    for (const [key, value] of Object.entries(enabled as Record<string, unknown>)) {
      if (value !== true) continue
      const at = key.lastIndexOf('@')
      if (at <= 0 || key.slice(0, at) !== plugin) continue
      const marketplace = key.slice(at + 1)
      if (isHomeName(marketplace) || !isMarketplaceName(marketplace)) continue
      if (found.some(c => c.marketplace === marketplace && c.scope === scope)) continue
      found.push({ marketplace, scope })
    }
  }
  return found
}
