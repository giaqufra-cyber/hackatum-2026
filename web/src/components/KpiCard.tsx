import { animate, motion, useMotionValue, useTransform } from 'framer-motion'
import { useEffect } from 'react'
import type { Kpi } from '../data/mock'

// KPI tile with a count-up animation: numbers that "grow" on screen read as impact.
export function KpiCard({ kpi, index }: { kpi: Kpi; index: number }) {
  const mv = useMotionValue(0)
  const decimals = Number.isInteger(kpi.value) ? 0 : 1
  const shown = useTransform(mv, (v) => v.toFixed(decimals))

  useEffect(() => {
    const controls = animate(mv, kpi.value, { duration: 1.4, delay: index * 0.12, ease: 'easeOut' })
    return () => controls.stop()
  }, [kpi.value, index, mv])

  return (
    <motion.div
      initial={{ opacity: 0, y: 16 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ delay: index * 0.08 }}
      className="rounded-2xl bg-white p-5 shadow-sm ring-1 ring-slate-200"
    >
      <p className="text-sm text-slate-500">{kpi.label}</p>
      <p className="mt-2 text-3xl font-semibold tracking-tight">
        <motion.span>{shown}</motion.span>
        {kpi.unit && <span className="ml-1 text-lg text-slate-400">{kpi.unit}</span>}
      </p>
      {kpi.delta !== 0 && (
        <p className={`mt-1 text-sm ${kpi.delta > 0 ? 'text-emerald-600' : 'text-rose-600'}`}>
          {kpi.delta > 0 ? '▲' : '▼'} {Math.abs(kpi.delta * 100).toFixed(0)}% vs today
        </p>
      )}
    </motion.div>
  )
}
