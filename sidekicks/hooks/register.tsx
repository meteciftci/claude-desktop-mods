import type { EngineInterface, Register } from 'claude-code'

const EVERY_MS = 10 * 1000
// How long the toast of an ended run stays.
const TOAST_MS = 15 * 1000
// How often left-behind worktrees are looked after, while there is any.
const SWEEP_MS = 60 * 1000
const AGENTS: Record<string, string> = { codex: 'Codex', agy: 'Antigravity' }
const TONES = {
  done: { mark: '✅', sound: 'sounds/done.wav' },
  failed: { mark: '❌', sound: 'sounds/failed.wav' },
  cancelled: { mark: '⏹', sound: undefined },
} as const

// Everything the person reads, in the language the plugin is set to.
const TEXT = {
  en: {
    done: 'finished',
    failed: 'failed',
    cancelled: 'cancelled',
    waiting: 'worktree waiting to be landed',
    second: 's',
    minute: 'm',
    hour: 'h',
    missing: (list: string) => `⚠️ Something is missing · ${list} · Details: /sidekicks:setup`,
    swept: (name: string) => `🧹 Removed the worktree of ${name}: its commits are in the project`,
    needs: {
      git: 'git is not installed',
      agent: 'neither Codex nor Antigravity (agy) is installed: npm install -g @openai/codex',
      'codex-flags': 'Codex is out of date: update it',
      'codex-login': 'Codex is not signed in: codex login',
      'default-agent': 'Codex is missing: install it or set SIDEKICKS_AGENT=agy',
      'agy-flags': 'agy is out of date: agy update',
      jq: 'agy needs jq: brew install jq',
    } as Record<string, string>,
  },
  tr: {
    done: 'bitti',
    failed: 'hatayla bitti',
    cancelled: 'iptal edildi',
    waiting: 'worktree projeye alınmayı bekliyor',
    second: 'sn',
    minute: 'dk',
    hour: 'sa',
    missing: (list: string) => `⚠️ Eksik var · ${list} · Ayrıntı: /sidekicks:setup`,
    swept: (name: string) => `🧹 ${name} worktree'si silindi: commit'leri projede`,
    needs: {
      git: 'git kurulu değil',
      agent: 'Codex ya da Antigravity (agy) kurulu değil: npm install -g @openai/codex',
      'codex-flags': 'Codex eski: güncelle',
      'codex-login': 'Codex girişi yapılmamış: codex login',
      'default-agent': 'Codex yok: kur ya da SIDEKICKS_AGENT=agy ayarla',
      'agy-flags': 'agy eski: agy update',
      jq: 'agy için jq gerekli: brew install jq',
    } as Record<string, string>,
  },
}
let words = TEXT.en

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

// The desktop app starts without the login shell's PATH, so the CLIs would look missing.
export const DOCTOR_SCRIPT =
  'PATH="$PATH:$("${SHELL:-/bin/zsh}" -lc \'printf %s "$PATH"\' 2>/dev/null </dev/null):/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin"; ' +
  'exec bash "$1" doctor'
// How long the toast about missing dependencies stays.
const NEEDS_MS = 30 * 1000

// The ids the wrapper's doctor reports as missing or in need of attention.
export function needs(output: string) {
  return [...output.matchAll(/^(?:missing|warn) ([a-z-]+):/gm)].map(match => match[1] ?? '')
}

// Said when a session starts, once for each set of things that are missing:
// a plugin has no install step in which it could be said.
async function check($: EngineInterface) {
  try {
    // Where there is no /bin/sh (native Windows) this fails and nothing is said.
    const run = await $.process.run(['/bin/sh', '-c', DOCTOR_SCRIPT, 'sh', `${$.plugin.root}/scripts/sidekicks.sh`], { timeoutMs: 30000 })
    const ids = needs(run.stdout)
    const found = ids.join(' ')
    if (found === (((await $.store.get('needs')) as string | undefined) ?? '')) return
    await $.store.set('needs', found)
    if (!ids.length) return
    const list = ids.map(id => words.needs[id] ?? id).join(' · ')
    $.ui.toast(words.missing(list), { timeoutMs: NEEDS_MS })
  } catch {
    // The next session tries again.
  }
}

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
  const { second, minute, hour } = words
  if (seconds < 60) return `${seconds} ${second}`
  const minutes = Math.floor(seconds / 60)

  return minutes < 60 ? `${minutes} ${minute}` : `${Math.floor(minutes / 60)} ${hour} ${minutes % 60} ${minute}`
}

// What is said about a run that ended.
export function ending(run: Finished, seconds: number | undefined) {
  const code = /exit=(\d+)/.exec(run.result)?.[1]
  const tone: keyof typeof TONES = code === '0' ? 'done' : code === '130' ? 'cancelled' : 'failed'
  const parts = [AGENTS[run.agent] ?? run.agent]
  if (seconds !== undefined) parts.push(span(seconds))
  if (tone === 'failed') parts.push(`exit=${code ?? '?'}`)
  if (/ worktree=(?!removed)/.test(run.result)) parts.push(words.waiting)
  const headline = `${run.name} ${words[tone]}`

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
    $.ui.toast(words.swept(name ?? ''), { timeoutMs: TOAST_MS })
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

export const register: Register = (on, options) => {
  words = options.language === 'tr' ? TEXT.tr : TEXT.en

  on('session.start', async ($, e, next) => {
    $.clock.every(EVERY_MS, () => void look($))
    void look($)
    void check($)

    return next(e)
  })
}
