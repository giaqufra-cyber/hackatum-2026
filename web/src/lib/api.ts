// Thin API layer. Every call falls back to mock data if the backend is down:
// a live demo must never show a blank screen.
import * as mock from '../data/mock'

async function getJson<T>(path: string, fallback: T): Promise<T> {
  try {
    const res = await fetch(path)
    if (!res.ok) throw new Error(String(res.status))
    return (await res.json()) as T
  } catch {
    return fallback
  }
}

export const api = {
  kpis: () => getJson('/api/kpis', mock.kpis),
  timeseries: () => getJson('/api/timeseries', mock.timeseries),
  places: () => getJson('/api/places', mock.places),

  async chat(messages: { role: 'user' | 'assistant'; content: string }[]): Promise<string> {
    try {
      const res = await fetch('/api/chat', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ messages }),
      })
      if (!res.ok) throw new Error(String(res.status))
      const data = (await res.json()) as { reply: string }
      return data.reply
    } catch {
      return 'Backend offline: start it with `make api` (demo fallback answer).'
    }
  },
}
