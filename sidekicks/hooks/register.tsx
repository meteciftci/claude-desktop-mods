import type { EngineInterface, Register } from 'claude-code'

const EVERY_MS = 10 * 1000
// How long the toast of an ended run stays.
const TOAST_MS = 15 * 1000
// How often left-behind worktrees are looked after, while there is any.
const SWEEP_MS = 60 * 1000
const AGENTS: Record<string, string> = { codex: 'Codex', agy: 'Antigravity' }
const TONES = {
  done: { mark: '✅', words: 'bitti', sound: 'sounds/done.wav' },
  failed: { mark: '❌', words: 'hatayla bitti', sound: 'sounds/failed.wav' },
  cancelled: { mark: '⏹', words: 'iptal edildi', sound: undefined },
} as const

// The runs of this project. A running one is "R|name|agent|started": no result
// recorded yet and the recorded process is there. A finished one is
// "D|name|agent|result line", followed by "W|name" while it still has a worktree.
export const RUNS_SCRIPT = [
  'cd "${SIDEKICKS_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}" || exit 0',
  'for d in .sidekicks-runs/*/; do d=${d%/}',
  '[ -d "$d" ] || continue',
  'agent=$(cat "$d/agent" 2>/dev/null)',
  'if [ -s "$d/done" ]; then printf "D|%s|%s|%s\\n" "${d##*/}" "$agent" "$(head -n 1 "$d/done")"; [ ! -e "$d/wt" ] || printf "W|%s\\n" "${d##*/}"; continue; fi',
  'pid=$(cat "$d/pid" 2>/dev/null)',
  '[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || continue',
  // A later process can get the same id: the recorded start time tells them apart.
  '[ ! -s "$d/pidstart" ] || [ "$(LC_ALL=C TZ=UTC0 ps -o lstart= -p "$pid" 2>/dev/null)" = "$(cat "$d/pidstart")" ] || continue',
  'printf "R|%s|%s|%s\\n" "${d##*/}" "$agent" "$(cat "$d/started" 2>/dev/null)"',
  'done',
].join('\n')

export type Running = { name: string; seconds?: number }
export type Finished = { name: string; agent: string; result: string }

export function parseRuns(output: string, now: number): { running: Running[]; finished: Finished[] } {
  const running: Running[] = []
  const finished: Finished[] = []
  for (const line of output.split('\n')) {
    const [kind, name = '', agent = '', rest = ''] = line.split('|')
    if (!name) continue
    if (kind === 'R') {
      running.push({ name, seconds: Number(rest) ? Math.max(0, Math.round(now / 1000 - Number(rest))) : undefined })
    } else if (kind === 'D') {
      finished.push({ name, agent: agent || 'codex', result: rest })
    }
  }

  return { running, finished }
}

export function span(seconds: number) {
  if (seconds < 60) return `${seconds} sn`
  const minutes = Math.floor(seconds / 60)

  return minutes < 60 ? `${minutes} dk` : `${Math.floor(minutes / 60)} sa ${minutes % 60} dk`
}

// What is said about a run that ended.
export function ending(run: Finished, seconds: number | undefined) {
  const code = /exit=(\d+)/.exec(run.result)?.[1]
  const tone: keyof typeof TONES = code === '0' ? 'done' : code === '130' ? 'cancelled' : 'failed'
  const parts = [AGENTS[run.agent] ?? run.agent]
  if (seconds !== undefined) parts.push(span(seconds))
  if (tone === 'failed') parts.push(`exit=${code ?? '?'}`)
  if (/ worktree=(?!removed)/.test(run.result)) parts.push('worktree projeye alınmayı bekliyor')
  const headline = `${run.name} ${TONES[tone].words}`

  return { tone, title: `Sidekicks · ${headline}`, detail: parts.join(' · '), toast: [`${TONES[tone].mark} ${headline}`, ...parts].join(' · ') }
}

// The runs that were running at the last look; unknown until the first one.
let seen: Map<string, { seconds?: number; at: number }> | undefined
let isLooking = false

// A toast, a sound, and a system notification for who is away.
async function announce($: EngineInterface, list: ReturnType<typeof ending>[]) {
  const loudest = list.find(one => one.tone === 'failed') ?? list.find(one => one.tone === 'done')
  const sound = loudest && TONES[loudest.tone].sound
  // Not awaited: nothing waits on the clip, and a host with no player stays silent.
  if (sound) void $.audio.play({ asset: sound }).catch(() => undefined)
  for (const one of list) {
    $.ui.toast(one.toast, { timeoutMs: TOAST_MS })
    try {
      await $.ui.notify(one.detail, { title: one.title })
    } catch {
      // The toast is there either way.
    }
  }
}

let swept: number | undefined

// A worktree whose commits were merged with git, not landed, is removed by the wrapper.
async function sweep($: EngineInterface, now: number) {
  if (swept !== undefined && now - swept < SWEEP_MS) return
  swept = now
  const output = (await $.process.run(['bash', `${$.plugin.root}/scripts/sidekicks.sh`, 'sweep'], { timeoutMs: 60000 })).stdout
  for (const [, name] of output.matchAll(/^removed worktree: (\S+)/gm)) {
    $.ui.toast(`🧹 ${name} worktree'si silindi: commit'leri projede`, { timeoutMs: TOAST_MS })
  }
}

async function look($: EngineInterface) {
  if (isLooking) return
  isLooking = true
  try {
    // Where there is no /bin/sh (native Windows) this fails and nothing is said.
    const output = (await $.process.run(['/bin/sh', '-c', RUNS_SCRIPT], { timeoutMs: 5000 })).stdout
    const now = await $.clock.now()
    const { running, finished } = parseRuns(output, now)
    const before = seen
    seen = new Map(running.map(run => [run.name, { seconds: run.seconds, at: now }]))
    const list = finished.flatMap(run => {
      const last = before?.get(run.name)
      if (!last) return []
      const seconds = last.seconds === undefined ? undefined : last.seconds + Math.round((now - last.at) / 1000)

      return [ending(run, seconds)]
    })
    if (list.length) await announce($, list)
    if (/^W\|/m.test(output)) await sweep($, now)
  } catch {
    // The next look tries again.
  } finally {
    isLooking = false
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    $.clock.every(EVERY_MS, () => void look($))
    void look($)

    return next(e)
  })
}
