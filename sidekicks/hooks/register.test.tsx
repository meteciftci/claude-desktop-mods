import { expect, mock, test } from 'claude-code/testing'

import { ending, needs, parseRuns } from './register'

// The test runner has timers; the hooks module's own environment does not.
declare function setTimeout(done: () => void, ms: number): unknown
const settle = async () => {
  for (let i = 0; i < 50; i++) await new Promise<void>(done => setTimeout(done, 2))
}

const RUNNING = 'R|parser|codex|1\nR|bakis|agy|\nR|uc|codex|\nD|eski|codex|exit=0 out=x\n'
const LATER = 'R|bakis|agy|\nD|parser|codex|exit=0 out=x\nD|uc|codex|exit=1 out=x\nD|eski|codex|exit=0 out=x\n'

test('a run seen running that ends gets a toast, one sound and a notification', { options: { language: 'tr' } }, async ($, on) => {
  const toasts: string[] = []
  const titles: string[] = []
  const played: string[] = []
  let runs = RUNNING
  const clock = mock.clock(on)
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('ui.toast', (_, e) => {
    toasts.push(JSON.stringify(e))

    return { value: undefined }
  })
  on('ui.notify', (_, e) => {
    titles.push(e.title ?? '')

    return { value: { isSent: true, channel: 'client' } as const }
  })
  on('audio.play', (_, e) => {
    played.push(JSON.stringify(e))

    return { value: undefined }
  })
  on('process.run', () => ({
    value: { exitCode: 0, stdout: runs, stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
  }))

  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await settle()
  // What had ended before the session is not announced.
  expect(toasts).toHaveLength(0)
  runs = LATER
  await clock.advance(10000)
  await settle()
  expect(toasts).toHaveLength(2)
  expect(toasts[0]).toContain('✅ parser bitti · Codex')
  expect(toasts[1]).toContain('❌ uc hatayla bitti · Codex · exit=1')
  expect(toasts[0]).toContain('15000')
  expect(titles).toEqual(['Sidekicks · parser bitti', 'Sidekicks · uc hatayla bitti'])
  expect(played).toHaveLength(1)
  expect(played[0]).toContain('failed.wav')
  // Said once only.
  await clock.advance(10000)
  await settle()
  expect(toasts).toHaveLength(2)
})

test('a worktree left behind is swept, at most once a minute', { options: { language: 'tr' } }, async ($, on) => {
  const clock = mock.clock(on)
  const toasts: string[] = []
  let sweeps = 0
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('ui.toast', (_, e) => {
    toasts.push(JSON.stringify(e))

    return { value: undefined }
  })
  on('process.run', (_, e) => {
    const isSweep = e.argv[2] === 'sweep'
    if (isSweep) sweeps++
    const stdout = isSweep ? 'removed worktree: vmsplit (its commits are already in the project)\n' : 'D|vmsplit|codex|exit=0 out=x\nW|vmsplit\n'

    return { value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  await $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await settle()
  await clock.advance(30000)
  await settle()
  expect(sweeps).toBe(1)
  expect(toasts[0]).toContain('vmsplit worktree')
  await clock.advance(40000)
  await settle()
  expect(sweeps).toBe(2)
})

test('what is missing is said at session start, once', { options: { language: 'tr' } }, async ($, on) => {
  mock.clock(on)
  mock.store(on)
  const toasts: string[] = []
  const report = 'ok git: git version 2\nmissing codex-login: not signed in\nmissing jq: agy needs jq\n'
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('ui.toast', (_, e) => {
    toasts.push(JSON.stringify(e))

    return { value: undefined }
  })
  on('process.run', (_, e) => ({
    value: { exitCode: 1, stdout: e.argv[2]?.includes('doctor') ? report : '', stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
  }))
  const start = () => $.session.start({ cwd: '/', surface: 'desktop', isInteractive: true })
  await start()
  await settle()
  expect(toasts).toHaveLength(1)
  expect(toasts[0]).toContain('codex login')
  expect(toasts[0]).toContain('brew install jq')
  await start()
  await settle()
  expect(toasts).toHaveLength(1)
  expect(needs(report)).toEqual(['codex-login', 'jq'])
})

test('runs are read as running or finished, and an ending is put in words', () => {
  const { running, finished } = parseRuns(LATER, 0)
  expect(running.map(run => run.name)).toEqual(['bakis'])
  expect(finished.map(run => ending(run, 240).title)).toEqual([
    'Sidekicks · parser finished',
    'Sidekicks · uc failed',
    'Sidekicks · eski finished',
  ])
  expect(ending({ name: 'w', agent: 'agy', result: 'exit=0 out=x worktree=/p/wt' }, 240).detail).toBe('Antigravity · 4 m · worktree waiting to be landed')
  expect(ending({ name: 'w', agent: 'codex', result: 'exit=130 out=x worktree=removed(no-changes)' }, undefined).toast).toBe('⏹ w cancelled · Codex')
})
