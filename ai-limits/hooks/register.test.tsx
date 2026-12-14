import { expect, test } from 'claude-code/testing'

import { barSvg, parseGemini, parseRuns, until } from './register'

const HOUR = 3600 * 1000
// The test runner has timers; the hooks module's own environment does not.
declare function setTimeout(done: () => void, ms: number): unknown
const settle = async () => {
  for (let i = 0; i < 50; i++) await new Promise<void>(done => setTimeout(done, 2))
}
const LIMITLER = {
  command: 'limitler',
  args: '',
  origin: { kind: 'composer' },
  presentation: { isFullscreen: false, columns: 100 },
} as const

const CODEX = [
  '{"id":1,"result":{}}',
  '{"id":2,"result":{"accountId":"secret","rateLimits":{"primary":{"usedPercent":45,"windowDurationMins":300,"resetsAt":999},"secondary":{"usedPercent":95,"windowDurationMins":10080,"resetsAt":999}}}}',
].join('\n')

// What `agy -p /usage --output-format json` prints.
const AGY = JSON.stringify({
  conversation_id: '',
  status: 'SUCCESS',
  response: 'Gemini Models\tWeekly Limit Remaining\t68%',
  command: {
    name: 'usage',
    data: {
      groups: [
        {
          name: 'Gemini Models',
          buckets: [
            { id: 'gemini-weekly', window: 'weekly', remaining_fraction: 0.68, reset_time: new Date(2 * HOUR).toISOString() },
            { id: 'gemini-5h', window: '5h', remaining_fraction: 0.95, reset_time: '1970-01-01T00:00:00Z' },
          ],
        },
        {
          name: 'Claude and GPT models',
          buckets: [{ id: '3p-weekly', window: 'weekly', remaining_fraction: 0.5, reset_time: '2026-12-09T18:51:29Z' }],
        },
      ],
    },
  },
})

let codexUsed = 45
const codex = () => CODEX.replace('"usedPercent":45', `"usedPercent":${codexUsed}`)
const RUNS = 'R|parser|codex|1\nR|bakis|agy|\nR|uc|codex|\nR|dort|codex|\nD|eski|codex|exit=0 out=x\n'

test('the band shows what is left of the six quotas, and warns once about a low one', { options: { language: 'tr' } }, async ($, on) => {
  const stored = new Map<string, unknown>()
  const told: string[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('command.register', () => ({ value: { command: 'limitler' } }))
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)

    return <Text>engine</Text>
  })
  on('session.usage', () => ({
    value: {
      startedAt: 0,
      context: { window: 200000 },
      rateLimits: [
        { kind: 'five_hour', percentUsed: 12, resetsAt: new Date(HOUR + 30 * 60000).toISOString() },
        { kind: 'seven_day', percentUsed: 7 },
      ],
    },
  }))
  on('store.get', (_, e) => ({ value: stored.get(e.key) }))
  on('store.set', (_, e) => {
    stored.set(e.key, e.value)

    return { value: undefined }
  })
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: 0 }))
  on('ui.notify', (_, e) => {
    told.push(e.text)

    return { value: { isSent: true, channel: 'client' } as const }
  })
  on('process.run', (_, e) => {
    const script = e.argv[2] ?? ''
    const stdout = script.includes('.sidekicks-runs') ? RUNS : script.includes('app-server') ? codex() : script.includes('/usage') ? AGY : ''

    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })

  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  // The reading runs behind session start.
  await settle()

  const band = await $.ui.mount({
    plugin: 'ai-limits',
    component: 'AbovePrompt',
    surface: 'desktop',
    props: { hasSurvey: false, isCollapsed: false, isWorking: false, maxRows: 8, bodyColumns: 100, scroll: { offset: 0, bodyRows: 7 }, view: {} },
  })
  for (const text of [/^Claude$/, /^Codex$/, /^Gemini$/, /^%88$/, /^%93$/, /^%55$/, /^%5$/, /^%95$/, /^%68$/, /^1sa 30dk$/, /^2sa 0dk$/]) {
    expect(await band.find({ type: 'Text', text })).toBeDefined()
  }
  expect(await band.find({ type: 'Text', text: /%50|\$|secret/ })).toBeUndefined()
  expect(await band.find({ type: 'Svg' })).toBeDefined()
  for (const text of [/^Ajanlar$/, /parser/, /Antigravity/, /^\+1$/]) {
    expect(await band.find({ type: 'Text', text })).toBeDefined()
  }
  expect(await band.find({ type: 'Text', text: /dort/ })).toBeUndefined()

  // The Codex week is at 5%: one warning, and not again on the next reading.
  expect(told.filter(text => text.startsWith('Codex: haftalık limitin %5'))).toHaveLength(1)
  expect(told.some(text => /Claude|Gemini/.test(text))).toBe(false)

  // The refresh button reads every tool again at once.
  expect((await band.find({ type: 'Button', key: 'refresh' }))?.props.label).toBe('↻')
  // It floats at the top right: no row holds it, so the rows stay the same shape.
  expect((await band.find({ type: 'Box', key: 'refresh-slot' }))?.props).toMatchObject({ position: 'absolute', top: 0, right: 0 })
  const shapes = []
  for (const key of ['claude', 'codex', 'gemini']) {
    const row = await band.find({ type: 'Box', key })
    shapes.push((row?.children as { type?: string }[]).map(child => child.type))
    expect(JSON.stringify(row?.children)).not.toContain('Button')
  }
  expect(shapes[1]).toEqual(shapes[0])
  expect(shapes[2]).toEqual(shapes[0])
  // A one-digit percent takes the same room as a longer one, so reset times line up.
  expect((await band.find({ type: 'Box', key: 'left' }))?.props).toMatchObject({ width: 5, flexShrink: 0 })
  codexUsed = 50
  await band.press({ key: 'refresh' })
  expect(await band.find({ type: 'Text', text: /^%50$/ })).toBeDefined()
  // Back to its resting label once the reading is done.
  expect((await band.find({ type: 'Button', key: 'refresh' }))?.props.label).toBe('↻')

  await $.command.run(LIMITLER)
  expect(await band.find({ type: 'Text', text: /^Claude$/ })).toBeUndefined()
  expect(stored.get('isHidden')).toBe(true)
  await $.command.run(LIMITLER)
  await settle()
  expect(await band.find({ type: 'Text', text: /^Claude$/ })).toBeDefined()
  expect(told.filter(text => text.startsWith('Codex:'))).toHaveLength(1)
  await band.unmount()
})

test('unless set otherwise the band and its command are in English', async ($, on) => {
  const named: string[] = []
  const atOnce: unknown[] = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('command.register', (_, e) => {
    named.push(e.name)
    atOnce.push(e.immediate)

    return { value: { command: e.name } }
  })
  on('ui.render', ($, e) => {
    const { Text } = $.ui.resolve(e)

    return <Text>engine</Text>
  })
  on('session.usage', () => ({ value: { startedAt: 0, context: { window: 200000 }, rateLimits: [{ kind: 'five_hour', percentUsed: 12 }] } }))
  on('store.get', () => ({ value: undefined }))
  on('store.set', () => ({ value: undefined }))
  on('clock.every', () => ({ value: undefined }))
  on('clock.now', () => ({ value: 0 }))
  on('process.run', () => ({ value: { exitCode: 0, stdout: '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }))
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await settle()
  const band = await $.ui.mount({
    plugin: 'ai-limits',
    component: 'AbovePrompt',
    surface: 'desktop',
    props: { hasSurvey: false, isCollapsed: false, isWorking: false, maxRows: 8, bodyColumns: 100, scroll: { offset: 0, bodyRows: 7 }, view: {} },
  })
  for (const text of [/^5 hours$/, /^Week$/, /^88%$/, /^no data$/]) {
    expect(await band.find({ type: 'Text', text })).toBeDefined()
  }
  expect(named).toEqual(['limits'])
  expect(atOnce).toEqual([true])
  await band.unmount()
})

test('agy usage keeps the Gemini group and drops an unused reset time', () => {
  const quota = parseGemini(`some banner\n${AGY}\n`)
  expect(Math.round(quota.week!.used)).toBe(32)
  expect(quota.week!.resetsAt).toBe(new Date(2 * HOUR).toISOString())
  expect(Math.round(quota.short!.used)).toBe(5)
  expect(quota.short!.resetsAt).toBeUndefined()
  expect(parseGemini('not json')).toEqual({})
})

test('only running runs are listed', () => {
  expect(parseRuns(RUNS, 61000).map(run => [run.name, run.seconds])).toEqual([['parser', 60], ['bakis', undefined], ['uc', undefined], ['dort', undefined]])
})

test('a bar is 100 squares, as many lit as percent left', () => {
  expect(barSvg(55).match(/<rect/g)).toHaveLength(100)
  expect(barSvg(55).match(/#80808045/g)).toHaveLength(45)
})

test('a reset time is shown short', () => {
  expect(until(new Date(45 * 60000).toISOString(), 0)).toBe('45m')
  expect(until(new Date(26 * HOUR + 60000).toISOString(), 0)).toBe('1d 2h')
  expect(until(new Date(0).toISOString(), 1)).toBe('')
})
