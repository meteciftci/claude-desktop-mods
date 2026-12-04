export type Win = { used: number; resetsAt?: string }

export type Quota = { short?: Win; week?: Win }

export type Limits = { claude: Quota; codex: Quota; gemini: Quota }

export type Run = { name: string; agent: string; seconds?: number }

declare module 'claude-code' {
  interface PluginState {
    'ai-limits': { limits: Shaped<Limits>; isHidden: boolean; isRefreshing: boolean; runs: Run[] }
  }
}
