import { AnimatePresence, motion } from 'framer-motion'
import { Boxes, Database, LayoutDashboard, Map, MessageSquare } from 'lucide-react'
import { useEffect, useState } from 'react'
import { Assistant } from './pages/Assistant'
import { Dashboard } from './pages/Dashboard'
import { DataView } from './pages/DataView'
import { MapView } from './pages/MapView'
import { Scene } from './pages/Scene'

// Change these 2 lines with the project name and the one-line pitch.
const PROJECT = 'ProjectName'
const TAGLINE = 'One sentence: who it helps and what changes for them.'

const tabs = [
  { id: 'dashboard', label: 'Dashboard', icon: LayoutDashboard, el: <Dashboard /> },
  { id: 'scene', label: '3D view', icon: Boxes, el: <Scene /> },
  { id: 'map', label: 'Map', icon: Map, el: <MapView /> },
  { id: 'assistant', label: 'Assistant', icon: MessageSquare, el: <Assistant /> },
  { id: 'data', label: 'Data', icon: Database, el: <DataView /> },
] as const

export default function App() {
  const [active, setActive] = useState<(typeof tabs)[number]['id']>('dashboard')

  // Pitch shortcuts: keys 1-5 switch view without touching the mouse.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.target as HTMLElement).tagName === 'INPUT') return
      const tab = tabs[Number(e.key) - 1]
      if (tab) setActive(tab.id)
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])

  const current = tabs.find((t) => t.id === active)!

  return (
    <div className="flex h-full">
      <aside className="hidden w-60 shrink-0 flex-col border-r border-slate-200 bg-white p-4 md:flex">
        <div className="mb-8 flex items-center gap-2 px-2">
          <div className="size-8 rounded-lg bg-brand" />
          <span className="text-lg font-semibold">{PROJECT}</span>
        </div>
        <nav className="space-y-1">
          {tabs.map((t, i) => (
            <button
              key={t.id}
              onClick={() => setActive(t.id)}
              className={`flex w-full items-center gap-3 rounded-xl px-3 py-2.5 text-left text-sm transition ${
                active === t.id ? 'bg-brand-soft font-medium text-brand' : 'text-slate-600 hover:bg-slate-100'
              }`}
            >
              <t.icon size={18} />
              <span className="flex-1">{t.label}</span>
              <kbd className="text-xs text-slate-400">{i + 1}</kbd>
            </button>
          ))}
        </nav>
        <p className="mt-auto px-2 text-xs text-slate-400">hackaTUM 2026</p>
      </aside>

      <main className="flex-1 overflow-y-auto p-6">
        <header className="mb-6">
          <h1 className="text-2xl font-semibold tracking-tight">{current.label}</h1>
          <p className="text-slate-500">{TAGLINE}</p>
        </header>
        <AnimatePresence mode="wait">
          <motion.div
            key={active}
            initial={{ opacity: 0, y: 12 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, y: -12 }}
            transition={{ duration: 0.25 }}
          >
            {current.el}
          </motion.div>
        </AnimatePresence>
      </main>
    </div>
  )
}
