import { ArrowDown, ArrowUp, ArrowUpDown, Search, Upload, X } from 'lucide-react'
import { useMemo, useRef, useState } from 'react'
import {
  Area,
  AreaChart,
  Bar,
  BarChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts'
import { KpiCard } from '../components/KpiCard'
import { sampleRows } from '../data/mock'
import {
  analyze,
  type ChartSpec,
  type ColType,
  type Dataset,
  dateValue,
  fmt,
  fromRecords,
  loadFile,
} from '../lib/dataset'

// Generic "drop any file" view: CSV or JSON -> KPIs, 2-3 automatic charts, sortable table.
// Everything runs in the browser (offline-safe). Great for showing the partner's data live.

let cache: Dataset | null = null // keeps the loaded file when switching tabs

const card = 'rounded-2xl bg-white p-5 shadow-sm ring-1 ring-slate-200'
const typeBadge: Record<ColType, string> = {
  number: 'bg-brand-soft text-brand',
  date: 'bg-sky-50 text-sky-700',
  text: 'bg-slate-100 text-slate-600',
}

export function DataView() {
  const [ds, setDs] = useState<Dataset | null>(cache)
  const [error, setError] = useState<string | null>(null)
  const [dragging, setDragging] = useState(false)
  const input = useRef<HTMLInputElement>(null)
  const insights = useMemo(() => (ds ? analyze(ds) : null), [ds])

  function show(next: Dataset | null) {
    cache = next
    setDs(next)
    setError(null)
  }

  async function open(file?: File) {
    if (!file) return
    try {
      show(await loadFile(file))
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not read this file.')
    }
  }

  return (
    <div
      className="space-y-6"
      onDragOver={(e) => {
        e.preventDefault()
        setDragging(true)
      }}
      onDragLeave={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget as Node)) setDragging(false)
      }}
      onDrop={(e) => {
        e.preventDefault()
        setDragging(false)
        open(e.dataTransfer.files[0])
      }}
    >
      <input
        ref={input}
        type="file"
        accept=".csv,.tsv,.txt,.json,text/csv,application/json"
        className="hidden"
        onChange={(e) => {
          open(e.target.files?.[0])
          e.target.value = ''
        }}
      />

      {!ds ? (
        <div
          className={`flex flex-col items-center justify-center gap-4 rounded-2xl border-2 border-dashed px-6 py-20 text-center transition ${
            dragging ? 'border-brand bg-brand-soft' : 'border-slate-300 bg-white'
          }`}
        >
          <div className="grid size-14 place-items-center rounded-2xl bg-brand-soft text-brand">
            <Upload size={26} />
          </div>
          <div>
            <p className="text-lg font-semibold">Drop a CSV or JSON file here</p>
            <p className="text-sm text-slate-500">
              Columns are detected automatically. Nothing is uploaded: it all stays in your browser.
            </p>
          </div>
          <div className="flex gap-2">
            <button onClick={() => input.current?.click()} className="rounded-xl bg-brand px-4 py-2 text-sm font-medium text-white">
              Choose file
            </button>
            <button
              onClick={() => show(fromRecords('sample-orders.csv', sampleRows))}
              className="rounded-xl bg-slate-100 px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-200"
            >
              Try sample data
            </button>
          </div>
          {error && <p className="text-sm text-rose-600">{error}</p>}
        </div>
      ) : (
        <>
          <section className={`${card} ${dragging ? 'ring-2 ring-brand' : ''}`}>
            <div className="flex flex-wrap items-center gap-3">
              <div className="min-w-0 flex-1">
                <p className="truncate font-semibold">{ds.name}</p>
                <p className="text-sm text-slate-500">
                  {fmt(ds.rows.length)} rows · {ds.columns.length} columns
                  {ds.truncated && ' · first 50,000 rows loaded'}
                </p>
              </div>
              <button onClick={() => input.current?.click()} className="flex items-center gap-2 rounded-xl bg-brand px-3 py-2 text-sm font-medium text-white">
                <Upload size={16} /> Load another
              </button>
              <button onClick={() => show(null)} className="rounded-xl bg-slate-100 p-2 text-slate-600 hover:bg-slate-200" title="Clear">
                <X size={18} />
              </button>
            </div>
            <div className="mt-4 flex flex-wrap gap-2">
              {ds.columns.map((c) => (
                <span key={c.key} className="rounded-lg bg-slate-50 px-2 py-1 text-xs ring-1 ring-slate-200">
                  {c.key} <span className={`ml-1 rounded px-1.5 py-0.5 ${typeBadge[c.type]}`}>{c.type}</span>
                </span>
              ))}
            </div>
            {error && <p className="mt-3 text-sm text-rose-600">{error}</p>}
          </section>

          {insights && (
            <div key={ds.name + ds.rows.length} className="grid grid-cols-2 gap-4 lg:grid-cols-4">
              {insights.kpis.map((k, i) => (
                <KpiCard key={k.label} kpi={k} index={i} />
              ))}
            </div>
          )}

          {insights && insights.charts.length > 0 && (
            <div className="grid gap-4 lg:grid-cols-2">
              {insights.charts.map((c) => (
                <ChartCard key={c.title} chart={c} wide={c.kind === 'area'} />
              ))}
            </div>
          )}

          <DataTable key={ds.name + ds.rows.length} ds={ds} />
        </>
      )}
    </div>
  )
}

function ChartCard({ chart, wide }: { chart: ChartSpec; wide: boolean }) {
  return (
    <section className={`${card} ${wide ? 'lg:col-span-2' : ''}`}>
      <h2 className="mb-4 font-semibold">{chart.title}</h2>
      <ResponsiveContainer width="100%" height={260}>
        {chart.kind === 'area' ? (
          <AreaChart data={chart.data}>
            <defs>
              <linearGradient id="g-data" x1="0" y1="0" x2="0" y2="1">
                <stop offset="0%" stopColor="var(--color-brand)" stopOpacity={0.35} />
                <stop offset="100%" stopColor="var(--color-brand)" stopOpacity={0} />
              </linearGradient>
            </defs>
            <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" />
            <XAxis dataKey="label" tick={{ fontSize: 12 }} minTickGap={24} />
            <YAxis tick={{ fontSize: 12 }} />
            <Tooltip />
            <Area type="monotone" dataKey="value" stroke="var(--color-brand)" strokeWidth={2.5} fill="url(#g-data)" animationDuration={1400} />
          </AreaChart>
        ) : chart.kind === 'bar' ? (
          <BarChart data={chart.data} layout="vertical">
            <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" horizontal={false} />
            <XAxis type="number" tick={{ fontSize: 12 }} />
            <YAxis type="category" dataKey="label" tick={{ fontSize: 12 }} width={100} />
            <Tooltip />
            <Bar dataKey="value" fill="var(--color-brand)" radius={[0, 6, 6, 0]} animationDuration={1400} />
          </BarChart>
        ) : (
          <BarChart data={chart.data}>
            <CartesianGrid strokeDasharray="3 3" stroke="#e2e8f0" vertical={false} />
            <XAxis dataKey="label" tick={{ fontSize: 11 }} interval="preserveStartEnd" />
            <YAxis tick={{ fontSize: 12 }} allowDecimals={false} />
            <Tooltip />
            <Bar dataKey="value" name="rows" fill="#94a3b8" radius={[6, 6, 0, 0]} animationDuration={1400} />
          </BarChart>
        )}
      </ResponsiveContainer>
    </section>
  )
}

const PAGE = 200 // rows rendered at once; sorting/filtering always uses the full data

function DataTable({ ds }: { ds: Dataset }) {
  const [sort, setSort] = useState<{ key: string; dir: 1 | -1 } | null>(null)
  const [query, setQuery] = useState('')

  const rows = useMemo(() => {
    let out = ds.rows
    const q = query.trim().toLowerCase()
    if (q) out = out.filter((r) => Object.values(r).some((v) => v !== null && String(v).toLowerCase().includes(q)))
    if (sort) {
      const type = ds.columns.find((c) => c.key === sort.key)?.type
      out = [...out].sort((a, b) => {
        const x = a[sort.key]
        const y = b[sort.key]
        if (x === null || y === null) return x === y ? 0 : x === null ? 1 : -1 // empty cells last
        if (type === 'number') return sort.dir * ((x as number) - (y as number))
        if (type === 'date') return sort.dir * (dateValue(String(x)) - dateValue(String(y)))
        return sort.dir * String(x).localeCompare(String(y), undefined, { numeric: true })
      })
    }
    return out
  }, [ds, query, sort])

  // click: ascending -> descending -> unsorted
  const toggle = (key: string) =>
    setSort((s) => (s?.key !== key ? { key, dir: 1 } : s.dir === 1 ? { key, dir: -1 } : null))

  return (
    <section className={card}>
      <div className="mb-4 flex flex-wrap items-center gap-3">
        <h2 className="flex-1 font-semibold">Table</h2>
        <label className="flex items-center gap-2 rounded-xl bg-slate-100 px-3 py-2 text-sm focus-within:ring-2 focus-within:ring-brand">
          <Search size={16} className="text-slate-400" />
          <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Filter rows…" className="w-48 bg-transparent outline-none" />
        </label>
      </div>
      <div className="max-h-[480px] overflow-auto rounded-xl ring-1 ring-slate-200">
        <table className="w-full text-sm">
          <thead className="sticky top-0 bg-slate-50 text-left">
            <tr>
              {ds.columns.map((c) => {
                const active = sort?.key === c.key
                const Icon = !active ? ArrowUpDown : sort.dir === 1 ? ArrowUp : ArrowDown
                return (
                  <th key={c.key} className="whitespace-nowrap border-b border-slate-200 px-3 py-2 font-medium">
                    <button
                      onClick={() => toggle(c.key)}
                      className={`flex items-center gap-1 ${c.type === 'number' ? 'ml-auto' : ''} ${active ? 'text-brand' : 'text-slate-600 hover:text-ink'}`}
                    >
                      {c.key}
                      <Icon size={14} className={active ? '' : 'text-slate-300'} />
                    </button>
                  </th>
                )
              })}
            </tr>
          </thead>
          <tbody>
            {rows.slice(0, PAGE).map((r, i) => (
              <tr key={i} className="odd:bg-white even:bg-slate-50/60 hover:bg-brand-soft/60">
                {ds.columns.map((c) => {
                  const v = r[c.key]
                  return (
                    <td
                      key={c.key}
                      className={`max-w-xs truncate whitespace-nowrap px-3 py-1.5 ${c.type === 'number' ? 'text-right tabular-nums' : ''}`}
                    >
                      {v === null ? <span className="text-slate-300">—</span> : typeof v === 'number' ? fmt(v) : v}
                    </td>
                  )
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="mt-3 text-xs text-slate-400">
        Showing {fmt(Math.min(PAGE, rows.length))} of {fmt(rows.length)} rows
        {query && ` matching “${query}”`}
      </p>
    </section>
  )
}
