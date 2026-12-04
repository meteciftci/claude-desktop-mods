import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Ended, Limits, Quota, Run, Win } from '../types'

const EVERY_MS = 5 * 60 * 1000
const RUNS_EVERY_MS = 10 * 1000
const RUNS_SHOWN = 3
// Cards of ended runs kept until closed; the oldest are dropped past this.
const ENDED_KEPT = 5
const TONES = {
  done: { color: '#2fa84f', mark: '✓', words: 'bitti', sound: 'sounds/done.wav' },
  failed: { color: '#d64545', mark: '✕', words: 'hatayla bitti', sound: 'sounds/failed.wav' },
  cancelled: { color: '#8a8a8a', mark: '■', words: 'iptal edildi', sound: undefined },
} as const
// Below this share left, a quota is reported once per window.
const LOW = 10
const AGENTS: Record<string, string> = { codex: 'Codex', agy: 'Antigravity' }
const TOOLS = [
  ['claude', 'Claude'],
  ['codex', 'Codex'],
  ['gemini', 'Gemini'],
] as const
const NAMES: Record<keyof Limits, string> = { claude: 'Claude', codex: 'Codex', gemini: 'Gemini' }

const empty: Limits = { claude: {}, codex: {}, gemini: {} }
const limits = atom({ plugin: 'ai-limits', key: 'limits' } as const, empty, {
  shape: 'limits-4',
})

const isHidden = atom({ plugin: 'ai-limits', key: 'isHidden' } as const, false)
const isRefreshing = atom({ plugin: 'ai-limits', key: 'isRefreshing' } as const, false)
const none: Run[] = []
const runs = atom({ plugin: 'ai-limits', key: 'runs' } as const, none)
const nothing: Ended[] = []
const ended = atom({ plugin: 'ai-limits', key: 'ended' } as const, nothing)

// The desktop app starts without the login shell's PATH, so the CLIs installed
// through Homebrew, npm or a version manager are looked up there too.
export const PATH_SETUP =
  'PATH="$PATH:$("${SHELL:-/bin/zsh}" -lc \'printf %s "$PATH"\' 2>/dev/null </dev/null):/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin"; '

// Agent jobs of the sidekicks plugin in this project. A running one is
// "R|name|agent|started": no result recorded yet and the recorded process is
// there. A finished one is "D|name|agent|result line".
export const RUNS_SCRIPT = [
  'cd "${SIDEKICKS_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}" || exit 0',
  'for d in .sidekicks-runs/*/; do d=${d%/}',
  '[ -d "$d" ] || continue',
  'agent=$(cat "$d/agent" 2>/dev/null)',
  'if [ -s "$d/done" ]; then printf "D|%s|%s|%s\\n" "${d##*/}" "$agent" "$(head -n 1 "$d/done")"; continue; fi',
  'pid=$(cat "$d/pid" 2>/dev/null)',
  '[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || continue',
  // A later process can get the same id: the recorded start time tells them apart.
  '[ ! -s "$d/pidstart" ] || [ "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p "$pid" 2>/dev/null)" = "$(cat "$d/pidstart")" ] || continue',
  'printf "R|%s|%s|%s\\n" "${d##*/}" "$agent" "$(cat "$d/started" 2>/dev/null)"',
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
export const AGY_SCRIPT = PATH_SETUP + 'agy -p /usage --output-format json </dev/null 2>/dev/null'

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
  for (const [which, label] of [['short', '5 saatlik'], ['week', 'haftalık']] as const) {
    const w = quota[which]
    if (!w) continue
    const id = `${tool}:${which}:${w.resetsAt ?? ''}`
    const left = remaining(w, now)
    if (left >= LOW) continue
    kept.add(id)
    if (warned.includes(id)) continue
    const wait = w.resetsAt ? until(w.resetsAt, now) : ''
    said.push(`${label} limitin %${left}'i kaldı${wait ? `, ${wait} sonra yenilenir` : ''}`)
  }
  const others = warned.filter(id => !id.startsWith(`${tool}:`))
  await $.store.set('warned', [...others, ...kept])
  if (said.length) await tell($, `${NAMES[tool]}: ${said.join('; ')}.`, 'AI limitleri')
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

export type Finished = { name: string; agent: string; result: string }

export function parseRuns(output: string, now: number): { running: Run[]; finished: Finished[] } {
  const running: Run[] = []
  const finished: Finished[] = []
  for (const line of output.split('\n')) {
    const [kind, name = '', agent = '', rest = ''] = line.split('|')
    // Only names the wrapper allows: a name goes into a prompt when its card is opened.
    if (!/^[A-Za-z0-9_-][A-Za-z0-9._-]*$/.test(name)) continue
    if (kind === 'R') {
      running.push({
        name,
        agent: agent || 'codex',
        seconds: Number(rest) ? Math.max(0, Math.round(now / 1000 - Number(rest))) : undefined,
      })
    } else if (kind === 'D') {
      finished.push({ name, agent: agent || 'codex', result: rest })
    }
  }

  return { running, finished }
}

// What the card of a run that ended says.
export function ending(run: Finished, seconds: number | undefined): Ended {
  const code = /exit=(\d+)/.exec(run.result)?.[1]
  const tone = code === '0' ? 'done' : code === '130' ? 'cancelled' : 'failed'
  const parts = [AGENTS[run.agent] ?? run.agent]
  if (seconds !== undefined) parts.push(span(seconds))
  if (tone === 'failed') parts.push(`exit=${code ?? '?'}`)
  if (/ worktree=(?!removed)/.test(run.result)) parts.push('worktree projeye alınmayı bekliyor')

  return { name: run.name, tone, title: `Sidekicks · ${run.name} ${TONES[tone].words}`, detail: parts.join(' · ') }
}

export function span(seconds: number) {
  if (seconds < 60) return `${seconds} sn`
  const minutes = Math.floor(seconds / 60)

  return minutes < 60 ? `${minutes} dk` : `${Math.floor(minutes / 60)} sa ${minutes % 60} dk`
}

// Time to a reset, short: "45dk", "2sa 18dk", "3g 23sa"; empty once it has passed.
export function until(resetsAt: string, now: number) {
  const minutes = Math.ceil((Date.parse(resetsAt) - now) / 60000)
  if (!(minutes > 0)) return ''
  if (minutes < 60) return `${minutes}dk`
  const hours = Math.floor(minutes / 60)
  if (hours < 24) return `${hours}sa ${minutes % 60}dk`

  return `${Math.floor(hours / 24)}g ${hours % 24}sa`
}

// The runs that were running at the last reading; unknown until the first one.
let seen: Map<string, { seconds?: number; at: number }> | undefined

// A card above the band, a sound, and a system notification for who is away.
async function announce($: EngineInterface, list: Ended[]) {
  await update($, ended, old => [...old.filter(card => !list.some(one => one.name === card.name)), ...list].slice(-ENDED_KEPT))
  const loudest = list.find(card => card.tone === 'failed') ?? list.find(card => card.tone === 'done')
  const sound = loudest && TONES[loudest.tone].sound
  // Not awaited: the reading does not wait for the clip, and a host with no player stays silent.
  if (sound) void $.audio.play({ asset: sound }).catch(() => undefined)
  for (const card of list) {
    try {
      await $.ui.notify(card.detail, { title: card.title })
    } catch {
      // The card is there either way.
    }
  }
}

async function close($: EngineInterface, name: string) {
  await update($, ended, old => old.filter(card => card.name !== name))
}

async function open($: EngineInterface, card: Ended) {
  await close($, card.name)
  await $.prompt.submit({
    text: `Sidekicks "${card.name}" işi: ${TONES[card.tone].words}. sidekicks:status becerisiyle bu işin sonucunu oku ve bana Türkçe özetle.`,
  })
}

async function readRuns($: EngineInterface) {
  const now = await $.clock.now()
  const { running, finished } = parseRuns(await shell($, RUNS_SCRIPT, 5000), now)
  await update($, runs, () => running)
  // A run that started again no longer has an ending to show.
  await update($, ended, old => old.filter(card => !running.some(run => run.name === card.name)))
  const before = seen
  seen = new Map(running.map(run => [run.name, { seconds: run.seconds, at: now }]))
  if (!before) return
  const list = finished.flatMap(run => {
    const last = before.get(run.name)
    if (!last) return []
    const seconds = last.seconds === undefined ? undefined : last.seconds + Math.round((now - last.at) / 1000)

    return [ending(run, seconds)]
  })
  if (list.length) await announce($, list)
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

// What is left, from 100 down to 0. A quota past its reset is whole again.
export function remaining(w: Win, now: number) {
  if (w.resetsAt && Date.parse(w.resetsAt) <= now) return 100

  return Math.round(Math.min(100, Math.max(0, 100 - w.used)))
}

// Red at 0, through orange and yellow, to green at 100.
export function shade(left: number) {
  const hue = (left / 100) * 120
  const channel = (n: number) => {
    const k = (n + hue / 30) % 12
    const value = 0.46 - 0.7 * 0.46 * Math.max(-1, Math.min(k - 3, 9 - k, 1))

    return Math.round(value * 255).toString(16).padStart(2, '0')
  }

  return `#${channel(0)}${channel(8)}${channel(4)}`
}

export function barSvg(left: number, width: number) {
  const full = Math.round((left / 100) * width)
  const fill = full ? `<rect width="${Math.max(full, 8)}" height="8" rx="4" fill="${shade(left)}"/>` : ''

  return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="8"><rect width="${width}" height="8" rx="4" fill="#80808055"/>${fill}</svg>`
}

// A drawn bar where the surface has vectors, block characters in a terminal.
function meter(ui: any, left: number) {
  const { Svg, Text } = ui
  if (!Svg) {
    const full = Math.round(left / 10)

    return <Text color={shade(left)}>{'█'.repeat(full) + '░'.repeat(10 - full)}</Text>
  }

  return <Svg source={barSvg(left, 110)} alt={`%${left} kaldı`} width={110} height={8} />
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({ name: 'limitler', description: 'Limit şeridini gizle ya da göster' })
    $.clock.every(EVERY_MS, () => void refresh($))
    $.clock.every(RUNS_EVERY_MS, () => void once('runs', () => readRuns($)))
    void refresh($)
    void once('runs', () => readRuns($))

    return next(e)
  })

  on('command.run', { command: 'limitler' }, async $ => {
    const hidden = (await $.store.get('isHidden')) !== true
    await $.store.set('isHidden', hidden)
    await update($, isHidden, () => hidden)
    if (!hidden) void refresh($)

    return { text: hidden ? 'Limit şeridi gizlendi.' : 'Limit şeridi gösteriliyor.' }
  })

  on('session.measure', async ($, e, next) => {
    await keep($, 'claude', claudeQuota(e.rateLimits))

    return next(e)
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const data = await read($, limits)
    const shown = TOOLS.filter(([id]) => data[id].short || data[id].week)
    const running = await read($, runs)
    const cards = await read($, ended)
    // A card of an ended run shows even where the band itself is hidden.
    const hasBand = (shown.length > 0 || running.length > 0) && !(await read($, isHidden))
    if (e.props.hasSurvey || (!hasBand && !cards.length)) return next(e)
    const now = await $.clock.now()
    const busy = await read($, isRefreshing)
    const ui = $.ui.resolve(e)
    const { Box, Text, Button } = ui
    const card = cards[0]

    const cell = (label: string, w: Win | undefined) => {
      const left = w ? remaining(w, now) : 0
      const wait = w?.resetsAt && left < 100 ? until(w.resetsAt, now) : ''

      return (
        <Box width={38} columnGap={1} alignItems="center">
          <Text dimColor>{label}</Text>
          {w ? meter(ui, left) : <Text dimColor>veri yok</Text>}
          {w && <Text color={shade(left)}>%{left}</Text>}
          {wait && <Text dimColor>{wait}</Text>}
        </Box>
      )
    }

    return (
      <Box flexDirection="column" width="100%">
        {card && (
          <Box key="ended" flexDirection="column" borderStyle="round" borderColor={TONES[card.tone].color} paddingX={1}>
            <Box columnGap={1}>
              <Text bold color={TONES[card.tone].color}>
                {TONES[card.tone].mark}
              </Text>
              <Text bold>{card.title}</Text>
            </Box>
            <Text dimColor>{card.detail}</Text>
            <Box columnGap={1}>
              <Button key="open" label="Sonucu incele" variant="primary" onPress={() => open($, card)} />
              <Button key="close" label="Kapat" onPress={() => close($, card.name)} />
              {cards.length > 1 && <Text dimColor>+{cards.length - 1} iş daha</Text>}
            </Box>
          </Box>
        )}
        {hasBand && (
          <Box flexDirection="column" width="100%" paddingRight={4}>
            {shown.map(([id, name]) => (
              <Box key={id} columnGap={2} alignItems="center">
                <Box width={8}>
                  <Text bold>{name}</Text>
                </Box>
                {cell('5 saat', data[id].short)}
                {cell('Hafta', data[id].week)}
              </Box>
            ))}
            {running.length > 0 && (
              <Box columnGap={2} alignItems="center">
                <Box width={8}>
                  <Text bold>Ajanlar</Text>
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
              <Button key="refresh" label={busy ? '…' : '↻'} plain dimColor onPress={() => (busy ? undefined : refreshNow($))} />
            </Box>
          </Box>
        )}
      </Box>
    )
  })
}
