import { useEffect, useState } from 'react'
import {
  Area,
  AreaChart,
  Bar,
  BarChart,
  CartesianGrid,
  Legend,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts'
import { KpiCard } from '../components/KpiCard'
import * as mock from '../data/mock'
import { api } from '../lib/api'

export function Dashboard() {
  const [kpis, setKpis] = useState(mock.kpis)
  const [series, setSeries] = useState(mock.timeseries)

  useEffect(() => {
    api.kpis().then(setKpis)
    api.timeseries().then(setSeries)
  }, [])

  return (
    <div className="space-y-6">
      <div className="grid grid-cols-2 gap-4 lg:grid-cols-4">
        {kpis.map((k, i) => (
          <KpiCard key={k.label} kpi={k} index={i} />
        ))}
      </div>

      <div className="grid gap-4 lg:grid-cols-3">
        <section className="rounded-2xl bg-white p-5 shadow-sm ring-1 ring-slate-200 lg:col-span-2">
          <h2 className="mb-4 font-semibold">Before vs. with our solution</h2>
          <ResponsiveContainer width="100%" height={280}>
            <AreaChart data={series}>
              <defs>
                <linearGradient id="g-us" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="0%" stopColor="var(--color-brand)" stopOpacity={0.35} />
                  <stop offset="100%" stopColor="var(--color-brand)" stopOpacity={0} />
                </linearGradient>
              </defs>
              <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" />
              <XAxis dataKey="t" tick={{ fontSize: 12 }} />
              <YAxis tick={{ fontSize: 12 }} />
              <Tooltip />
              <Legend />
              <Area type="monotone" dataKey="baseline" name="Today" stroke="#94a3b8" fill="transparent" animationDuration={1200} />
              <Area type="monotone" dataKey="withUs" name="With us" stroke="var(--color-brand)" strokeWidth={2.5} fill="url(#g-us)" animationDuration={1600} />
            </AreaChart>
          </ResponsiveContainer>
        </section>

        <section className="rounded-2xl bg-white p-5 shadow-sm ring-1 ring-slate-200">
          <h2 className="mb-4 font-semibold">Where time goes today</h2>
          <ResponsiveContainer width="100%" height={280}>
            <BarChart data={mock.categories} layout="vertical">
              <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" horizontal={false} />
              <XAxis type="number" tick={{ fontSize: 12 }} />
              <YAxis type="category" dataKey="name" tick={{ fontSize: 12 }} width={60} />
              <Tooltip />
              <Bar dataKey="value" name="% of time" fill="var(--color-brand)" radius={[0, 6, 6, 0]} animationDuration={1400} />
            </BarChart>
          </ResponsiveContainer>
        </section>
      </div>
    </div>
  )
}
