import { AnimatePresence, motion } from 'framer-motion'
import { Send } from 'lucide-react'
import { useState } from 'react'
import { api } from '../lib/api'

type Msg = { role: 'user' | 'assistant'; content: string }

// AI assistant / agent UI. The backend (api/main.py) decides which LLM to call
// and works offline with a scripted answer, so the demo never breaks.
export function Assistant() {
  const [messages, setMessages] = useState<Msg[]>([
    { role: 'assistant', content: 'Hi! Ask me anything about your case — I can analyse it and take action.' },
  ])
  const [input, setInput] = useState('')
  const [busy, setBusy] = useState(false)

  async function send() {
    const text = input.trim()
    if (!text || busy) return
    const next: Msg[] = [...messages, { role: 'user', content: text }]
    setMessages(next)
    setInput('')
    setBusy(true)
    const reply = await api.chat(next)
    setMessages([...next, { role: 'assistant', content: reply }])
    setBusy(false)
  }

  return (
    <div className="mx-auto flex h-[calc(100vh-9rem)] max-w-3xl flex-col rounded-2xl bg-white shadow-sm ring-1 ring-slate-200">
      <div className="flex-1 space-y-3 overflow-y-auto p-5">
        <AnimatePresence initial={false}>
          {messages.map((m, i) => (
            <motion.div
              key={i}
              initial={{ opacity: 0, y: 8 }}
              animate={{ opacity: 1, y: 0 }}
              className={`max-w-[80%] whitespace-pre-wrap rounded-2xl px-4 py-2.5 text-[15px] ${
                m.role === 'user' ? 'ml-auto bg-brand text-white' : 'bg-slate-100'
              }`}
            >
              {m.content}
            </motion.div>
          ))}
        </AnimatePresence>
        {busy && <p className="animate-pulse text-sm text-slate-400">Thinking…</p>}
      </div>
      <form
        className="flex gap-2 border-t border-slate-200 p-3"
        onSubmit={(e) => {
          e.preventDefault()
          send()
        }}
      >
        <input
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder="Type a message…"
          className="flex-1 rounded-xl bg-slate-100 px-4 py-2.5 outline-none focus:ring-2 focus:ring-brand"
        />
        <button className="rounded-xl bg-brand px-4 text-white disabled:opacity-50" disabled={busy}>
          <Send size={18} />
        </button>
      </form>
    </div>
  )
}
