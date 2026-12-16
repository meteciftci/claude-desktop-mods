import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Limits, Quota, Run, Win } from '../types'

const EVERY_MS = 5 * 60 * 1000
const RUNS_EVERY_MS = 10 * 1000
const RUNS_SHOWN = 3
// Above this share used, a quota is reported once per window.
const HIGH = 90
const AGENTS: Record<string, string> = { codex: 'Codex', agy: 'Antigravity' }
const TOOLS = [
  ['claude', 'Claude'],
  ['codex', 'Codex'],
  ['gemini', 'Gemini'],
] as const
const NAMES: Record<keyof Limits, string> = { claude: 'Claude', codex: 'Codex', gemini: 'Gemini' }

// Everything the person reads, in the language the plugin is set to.
const TEXT = {
  en: {
    title: 'AI limits',
    short: '5-hour',
    week: 'weekly',
    low: (window: string, used: number, wait: string) => `${used}% of the ${window} limit used${wait ? `, resets in ${wait}` : ''}`,
    shortLabel: '5 hours',
    weekLabel: 'Week',
    agents: 'Agents',
    noData: 'no data',
    percent: (used: number) => `${used}%`,
    used: (used: number) => `${used}% used`,
    second: 's',
    minute: 'm',
    hour: 'h',
    day: 'd',
  },
  tr: {
    title: 'AI limitleri',
    short: '5 saatlik',
    week: 'haftalık',
    low: (window: string, used: number, wait: string) => `${window} limitin %${used}'i kullanıldı${wait ? `, ${wait} sonra yenilenir` : ''}`,
    shortLabel: '5 saat',
    weekLabel: 'Hafta',
    agents: 'Ajanlar',
    noData: 'veri yok',
    percent: (used: number) => `%${used}`,
    used: (used: number) => `%${used} kullanıldı`,
    second: 'sn',
    minute: 'dk',
    hour: 'sa',
    day: 'g',
  },
}
let words = TEXT.en

const empty: Limits = { claude: {}, codex: {}, gemini: {} }
const limits = atom({ plugin: 'ai-limits', key: 'limits' } as const, empty, {
  shape: 'limits-4',
})

const isHidden = atom({ plugin: 'ai-limits', key: 'isHidden' } as const, false)
const isRefreshing = atom({ plugin: 'ai-limits', key: 'isRefreshing' } as const, false)
const none: Run[] = []
const runs = atom({ plugin: 'ai-limits', key: 'runs' } as const, none)

// The desktop app starts without the login shell's PATH, so the CLIs installed
// through Homebrew, npm or a version manager are looked up there too.
export const PATH_SETUP =
  'PATH="$PATH:$("${SHELL:-/bin/zsh}" -lc \'printf %s "$PATH"\' 2>/dev/null </dev/null):/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin"; '

// Running agent jobs of the sidekicks plugin in this project, as
// "R|name|agent|started": no result recorded yet and the recorded process is there.
export const RUNS_SCRIPT = [
  'cd "${SIDEKICKS_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}" || exit 0',
  'for d in .sidekicks-runs/*/; do d=${d%/}',
  '[ -d "$d" ] && [ ! -s "$d/done" ] || continue',
  'pid=$(cat "$d/pid" 2>/dev/null)',
  '[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || continue',
  // A later process can get the same id: the recorded start time tells them apart.
  '[ ! -s "$d/pidstart" ] || [ "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p "$pid" 2>/dev/null)" = "$(cat "$d/pidstart")" ] || continue',
  'printf "R|%s|%s|%s\\n" "${d##*/}" "$(cat "$d/agent" 2>/dev/null)" "$(cat "$d/started" 2>/dev/null)"',
  'done',
].join('\n')

// Codex is asked directly over its app server, which signs in by itself. The
// input stays open for a few seconds: the server drops a request on end of input.
const CODEX_REQUESTS = [
  '{"id":1,"method":"initialize","params":{"clientInfo":{"name":"ai-limits","version":"0.4.0"}}}',
  '{"method":"initialized","params":{}}',
  '{"id":2,"method":"account/rateLimits/read","params":{}}',
]
export const CODEX_SCRIPT =
  PATH_SETUP +
  `{ printf '%s\\n' ${CODEX_REQUESTS.map(line => `'${line}'`).join(' ')}; sleep 6; } | ` +
  'codex -s read-only -a never app-server 2>/dev/null'

// The Antigravity CLI answers /usage in print mode without starting a conversation.
// On Linux it reads its sign-in from a token file only in an SSH session: where
// the SSH variables are missing and such a file is there, it is told it is in one.
const AGY_SIGNIN =
  'if [ "$(uname -s)" = Linux ] && [ -z "$SSH_CONNECTION$SSH_CLIENT$SSH_TTY" ]; then ' +
  'for f in "$HOME"/.gemini/antigravity-cli/antigravity-oauth-token*; do ' +
  '[ ! -s "$f" ] || export SSH_CONNECTION="127.0.0.1 0 127.0.0.1 22"; done; fi; '
export const AGY_SCRIPT = PATH_SETUP + AGY_SIGNIN + 'agy -p /usage --output-format json </dev/null 2>/dev/null'

function sorted(list: { minutes: number; win: Win }[]): Quota {
  return {
    short: list.find(one => one.minutes === 300)?.win,
    week: list.find(one => one.minutes === 10080)?.win,
  }
}

export function parseCodex(output: string): Quota {
  for (const line of output.split('\n')) {
    let message: any
    try {
      message = JSON.parse(line)
    } catch {
      continue
    }
    const found = message?.id === 2 ? message.result?.rateLimits : undefined
    if (!found) continue

    return sorted(
      [found.primary, found.secondary]
        .filter(raw => typeof raw?.usedPercent === 'number')
        .map(raw => ({
          minutes: Number(raw.windowDurationMins),
          win: {
            used: raw.usedPercent,
            resetsAt: raw.resetsAt ? new Date(raw.resetsAt * 1000).toISOString() : undefined,
          },
        })),
    )
  }

  return {}
}

const AGY_WINDOWS: Record<string, number> = { '5h': 300, weekly: 10080 }

// Only the Gemini group is kept; Antigravity's other models have a group of their own.
export function parseGemini(output: string): Quota {
  for (const line of output.split('\n').reverse()) {
    let json: any
    try {
      json = JSON.parse(line)
    } catch {
      continue
    }
    const groups: any[] = json?.command?.data?.groups ?? []
    const group = groups.find(x => /^gemini/i.test(x?.name ?? ''))
    if (!group) continue

    return sorted(
      (group.buckets ?? [])
        .filter((x: any) => typeof x?.remaining_fraction === 'number' && AGY_WINDOWS[x?.window])
        .map((x: any) => ({
          minutes: AGY_WINDOWS[x.window]!,
          win: {
            used: 100 - x.remaining_fraction * 100,
            // A window not used yet has no reset time and comes as the epoch.
            resetsAt: x.reset_time && Date.parse(x.reset_time) > 0 ? x.reset_time : undefined,
          },
        })),
    )
  }

  return {}
}

function claudeQuota(list: readonly { kind: string; percentUsed: number; resetsAt?: string }[]): Quota {
  const pick = (kind: string) => {
    const one = list.find(x => x.kind === kind)

    return one && { used: one.percentUsed, resetsAt: one.resetsAt }
  }

  return { short: pick('five_hour'), week: pick('seven_day') }
}

async function tell($: EngineInterface, text: string, title: string) {
  try {
    const sent = await $.ui.notify(text, { title })
    if (sent.isSent) return
  } catch {
    // The toast below is shown instead.
  }
  $.ui.toast(text)
}

// A quota that runs low is reported once for each of its windows. The readings
// of the three tools end at any time, so the list of warnings is kept one at a time.
let warning: Promise<void> = Promise.resolve()

function warn($: EngineInterface, tool: keyof Limits, quota: Quota) {
  warning = warning.then(() => warnNow($, tool, quota)).catch(() => undefined)

  return warning
}

async function warnNow($: EngineInterface, tool: keyof Limits, quota: Quota) {
  const now = await $.clock.now()
  const warned = ((await $.store.get('warned')) as string[] | undefined) ?? []
  const kept = new Set<string>()
  const said: string[] = []
  for (const [which, label] of [['short', words.short], ['week', words.week]] as const) {
    const w = quota[which]
    if (!w) continue
    const id = `${tool}:${which}:${w.resetsAt ?? ''}`
    const used = usedShare(w, now)
    if (used <= HIGH) continue
    kept.add(id)
    if (warned.includes(id)) continue
    const wait = w.resetsAt ? until(w.resetsAt, now) : ''
    said.push(words.low(label, used, wait))
  }
  const others = warned.filter(id => !id.startsWith(`${tool}:`))
  await $.store.set('warned', [...others, ...kept])
  if (said.length) await tell($, `${NAMES[tool]}: ${said.join('; ')}.`, words.title)
}

// A reading that misses a window keeps the one read before.
async function keep($: EngineInterface, tool: keyof Limits, found: Quota) {
  const kept = ((await $.store.get(tool)) as Quota | undefined) ?? {}
  const quota: Quota = { short: found.short ?? kept.short, week: found.week ?? kept.week }
  await $.store.set(tool, quota)
  await update($, limits, old => ({ ...old, [tool]: quota }))
  await warn($, tool, quota)
}

async function shell($: EngineInterface, script: string, timeoutMs: number, cwd?: string) {
  try {
    return (await $.process.run(['/bin/sh', '-c', script], { timeoutMs, cwd })).stdout
  } catch {
    return ''
  }
}

export function parseRuns(output: string, now: number): Run[] {
  return output.split('\n').flatMap(line => {
    const [kind, name = '', agent = '', started = ''] = line.split('|')
    if (kind !== 'R' || !name) return []

    return [{ name, agent: agent || 'codex', seconds: Number(started) ? Math.max(0, Math.round(now / 1000 - Number(started))) : undefined }]
  })
}

export function span(seconds: number) {
  const { second, minute, hour } = words
  if (seconds < 60) return `${seconds} ${second}`
  const minutes = Math.floor(seconds / 60)

  return minutes < 60 ? `${minutes} ${minute}` : `${Math.floor(minutes / 60)} ${hour} ${minutes % 60} ${minute}`
}

// Time to a reset, short: "45m", "2h 18m", "3d 23h"; empty once it has passed.
export function until(resetsAt: string, now: number) {
  const minutes = Math.ceil((Date.parse(resetsAt) - now) / 60000)
  if (!(minutes > 0)) return ''
  const { minute, hour, day } = words
  if (minutes < 60) return `${minutes}${minute}`
  const hours = Math.floor(minutes / 60)
  if (hours < 24) return `${hours}${hour} ${minutes % 60}${minute}`

  return `${Math.floor(hours / 24)}${day} ${hours % 24}${hour}`
}

async function readRuns($: EngineInterface) {
  const now = await $.clock.now()
  const running = parseRuns(await shell($, RUNS_SCRIPT, 5000), now)
  await update($, runs, () => running)
}

// The choice is kept across sessions; each reading picks it up.
async function readChoice($: EngineInterface) {
  const hidden = (await $.store.get('isHidden')) === true
  await update($, isHidden, () => hidden)
}

// Each tool is read on its own, so a slow one does not hold the others back. A
// reading asked for while one is under way waits for that one.
const reading = new Map<string, Promise<unknown>>()

function once(key: string, work: () => Promise<unknown>) {
  const under = reading.get(key)
  if (under) return under
  const next = work()
    .catch(() => undefined)
    .finally(() => reading.delete(key))
  reading.set(key, next)

  return next
}

function refresh($: EngineInterface) {
  return Promise.all([
    once('choice', () => readChoice($)),
    once('claude', async () => keep($, 'claude', claudeQuota((await $.session.usage()).rateLimits))),
    once('codex', async () => keep($, 'codex', parseCodex(await shell($, CODEX_SCRIPT, 30000)))),
    once('gemini', async () => keep($, 'gemini', parseGemini(await shell($, AGY_SCRIPT, 60000, '/tmp')))),
  ])
}

// The refresh button: every tool and the running jobs at once, the button showing it is busy.
async function refreshNow($: EngineInterface) {
  await update($, isRefreshing, () => true)
  try {
    await Promise.all([refresh($), once('runs', () => readRuns($))])
  } finally {
    await update($, isRefreshing, () => false)
  }
}

// What is used, from 0 up to 100. A quota past its reset is unused again.
export function usedShare(w: Win, now: number) {
  if (w.resetsAt && Date.parse(w.resetsAt) <= now) return 0

  return Math.round(Math.min(100, Math.max(0, w.used)))
}

// Green at 0 used, through yellow and orange, to red at 100.
export function shade(used: number) {
  const hue = ((100 - used) / 100) * 120
  const channel = (n: number) => {
    const k = (n + hue / 30) % 12
    const value = 0.46 - 0.7 * 0.46 * Math.max(-1, Math.min(k - 3, 9 - k, 1))

    return Math.round(value * 255).toString(16).padStart(2, '0')
  }

  return `#${channel(0)}${channel(8)}${channel(4)}`
}

// 100 squares, 4 rows by 25 columns, one for each percent; they fill up from the left.
export function barSvg(used: number) {
  const squares = Array.from({ length: 100 }, (_, i) => {
    const fill = i < used ? shade(used) : '#80808045'

    return `<rect x="${Math.floor(i / 4) * 5}" y="${(i % 4) * 4}" width="3.5" height="3" fill="${fill}"/>`
  })

  return `<svg xmlns="http://www.w3.org/2000/svg" width="124" height="15">${squares.join('')}</svg>`
}

// A drawn bar where the surface has vectors, block characters in a terminal.
function meter(ui: any, used: number) {
  const { Svg, Text } = ui
  if (!Svg) {
    const full = Math.round(used / 10)

    return <Text color={shade(used)}>{'█'.repeat(full) + '░'.repeat(10 - full)}</Text>
  }

  return <Svg source={barSvg(used)} alt={words.used(used)} width={124} height={15} />
}

// Hides the band, or shows it again; the choice is kept. A button does this, so it
// never waits behind (or interrupts) an agent's turn the way a slash command does.
async function setHidden($: EngineInterface, hidden: boolean) {
  await $.store.set('isHidden', hidden)
  await update($, isHidden, () => hidden)
  if (!hidden) void refresh($)
}

export const register: Register = (on, options) => {
  const isTurkish = options.language === 'tr'
  words = isTurkish ? TEXT.tr : TEXT.en

  on('session.start', async ($, e, next) => {
    $.clock.every(EVERY_MS, () => void refresh($))
    $.clock.every(RUNS_EVERY_MS, () => void once('runs', () => readRuns($)))
    void refresh($)
    void once('runs', () => readRuns($))

    return next(e)
  })

  on('session.measure', async ($, e, next) => {
    await keep($, 'claude', claudeQuota(e.rateLimits))

    return next(e)
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const data = await read($, limits)
    const shown = TOOLS.filter(([id]) => data[id].short || data[id].week)
    const running = await read($, runs)
    const hasData = shown.length > 0 || running.length > 0
    if (e.props.hasSurvey || !hasData) return next(e)
    const ui = $.ui.resolve(e)
    const { Box, Text, Button } = ui
    // Hidden: one dim line is left, and its button brings the band back.
    if (await read($, isHidden)) {
      return (
        <Box width="100%">
          <Button key="show" label={`▸ ${words.title}`} plain dimColor onPress={() => setHidden($, false)} />
        </Box>
      )
    }
    const now = await $.clock.now()
    const busy = await read($, isRefreshing)

    const cell = (label: string, w: Win | undefined) => {
      const used = w ? usedShare(w, now) : 0
      const wait = w?.resetsAt && used > 0 ? until(w.resetsAt, now) : ''

      return (
        <Box width={40} columnGap={1} alignItems="center">
          <Text dimColor>{label}</Text>
          {w ? meter(ui, used) : <Text dimColor>{words.noData}</Text>}
          {/* As wide as "%100" whatever the number, so the reset times line up. */}
          {w && (
            <Box key="left" width={5} flexShrink={0}>
              <Text color={shade(used)}>{words.percent(used)}</Text>
            </Box>
          )}
          {wait && <Text dimColor>{wait}</Text>}
        </Box>
      )
    }

    return (
      <Box flexDirection="column" width="100%" paddingRight={4}>
        {shown.map(([id, name]) => (
          <Box key={id} columnGap={2} alignItems="center">
            <Box width={8}>
              <Text bold>{name}</Text>
            </Box>
            {cell(words.shortLabel, data[id].short)}
            {cell(words.weekLabel, data[id].week)}
          </Box>
        ))}
        {running.length > 0 && (
          <Box columnGap={2} alignItems="center">
            <Box width={8}>
              <Text bold>{words.agents}</Text>
            </Box>
            {running.slice(0, RUNS_SHOWN).map(run => (
              <Text>
                {run.name}
                <Text dimColor>
                  {' '}
                  {AGENTS[run.agent] ?? run.agent}
                  {run.seconds === undefined ? '' : `, ${span(run.seconds)}`}
                </Text>
              </Text>
            ))}
            {running.length > RUNS_SHOWN && <Text dimColor>+{running.length - RUNS_SHOWN}</Text>}
          </Box>
        )}
        {/* Out of the flow, so it sits at the top right without changing any row's size. */}
        <Box key="refresh-slot" position="absolute" top={0} right={0}>
          <Box columnGap={1}>
            <Button key="refresh" label={busy ? '…' : '↻'} plain dimColor onPress={() => (busy ? undefined : refreshNow($))} />
            <Button key="hide" label="×" plain dimColor onPress={() => setHidden($, true)} />
          </Box>
        </Box>
      </Box>
    )
  })
}
