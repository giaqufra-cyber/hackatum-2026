// Turns a dropped CSV/JSON file into a typed table + automatic KPIs and charts.
// Pure frontend, no dependencies: works offline, nothing leaves the browser.
import type { Kpi } from '../data/mock'

type Raw = string | number | boolean | null | undefined
export type Cell = string | number | null
export type Row = Record<string, Cell>
export type ColType = 'number' | 'date' | 'text'
export type Column = { key: string; type: ColType; distinct: number }
export type Dataset = { name: string; columns: Column[]; rows: Row[]; truncated: boolean }
export type ChartSpec = { kind: 'area' | 'bar' | 'hist'; title: string; data: { label: string; value: number }[] }

const MAX_ROWS = 50_000 // keeps the browser snappy on big exports

// --------------------------------------------------------------------------- loading
export async function loadFile(file: File): Promise<Dataset> {
  const text = await file.text()
  const looksJson = /\.json$/i.test(file.name) || /^\s*[[{]/.test(text)
  return looksJson ? fromJson(file.name, text) : fromCsv(file.name, text)
}

export function fromCsv(name: string, text: string): Dataset {
  const matrix = parseCsv(text)
  if (matrix.length < 2) throw new Error('The CSV needs a header row and at least one data row.')
  const header = uniqueKeys(matrix[0])
  const records = matrix.slice(1).map((r) => Object.fromEntries(header.map((h, i) => [h, r[i] ?? ''])))
  return fromRecords(name, records)
}

export function fromJson(name: string, text: string): Dataset {
  let data: unknown
  try {
    data = JSON.parse(text)
  } catch {
    throw new Error('This file is not valid JSON.')
  }
  const list = findArray(data)
  if (!list.length) throw new Error('No rows found: expected an array of objects.')
  return fromRecords(
    name,
    list.map((item) => (isObj(item) ? flatten(item) : { value: item as Raw })),
  )
}

export function fromRecords(name: string, records: Record<string, Raw>[]): Dataset {
  const raw = records.slice(0, MAX_ROWS)
  const keys: string[] = []
  const seen = new Set<string>()
  for (const r of raw) {
    for (const k of Object.keys(r)) {
      if (!seen.has(k)) {
        seen.add(k)
        keys.push(k)
      }
    }
  }
  const columns = keys.map((key) => detect(key, raw.map((r) => r[key])))
  const rows = raw.map((r) => {
    const row: Row = {}
    for (const c of columns) row[c.key] = normalize(r[c.key], c.type)
    return row
  })
  return { name, columns, rows, truncated: records.length > MAX_ROWS }
}

// Minimal RFC-4180 parser: quoted fields, escaped quotes, CRLF, auto-detected delimiter.
export function parseCsv(text: string): string[][] {
  text = text.replace(/^﻿/, '')
  const nl = text.indexOf('\n')
  const firstLine = nl === -1 ? text : text.slice(0, nl)
  const delim = [',', ';', '\t', '|'].reduce((best, d) =>
    firstLine.split(d).length > firstLine.split(best).length ? d : best,
  )
  const rows: string[][] = []
  let row: string[] = []
  let field = ''
  let quoted = false
  for (let i = 0; i < text.length; i++) {
    const c = text[i]
    if (quoted) {
      if (c !== '"') field += c
      else if (text[i + 1] === '"') {
        field += '"'
        i++
      } else quoted = false
    } else if (c === '"') quoted = true
    else if (c === delim) {
      row.push(field)
      field = ''
    }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i++
      row.push(field)
      rows.push(row)
      row = []
      field = ''
    } else field += c
  }
  if (field !== '' || row.length) {
    row.push(field)
    rows.push(row)
  }
  return rows.filter((r) => r.some((v) => v.trim() !== ''))
}

function uniqueKeys(header: string[]): string[] {
  const used = new Map<string, number>()
  return header.map((h, i) => {
    const base = h.trim() || `column_${i + 1}`
    const n = used.get(base) ?? 0
    used.set(base, n + 1)
    return n ? `${base}_${n + 1}` : base
  })
}

const isObj = (v: unknown): v is Record<string, unknown> =>
  typeof v === 'object' && v !== null && !Array.isArray(v)

// Accepts [..], {"items": [..]} or a single object.
function findArray(d: unknown): unknown[] {
  if (Array.isArray(d)) return d
  if (isObj(d)) {
    const arr = Object.values(d).find((v) => Array.isArray(v) && v.some(isObj))
    return (arr as unknown[] | undefined) ?? [d]
  }
  return []
}

// One level of nesting becomes "parent.child"; deeper values are kept as JSON text.
function flatten(o: Record<string, unknown>, prefix = '', out: Record<string, Raw> = {}) {
  for (const [k, v] of Object.entries(o)) {
    const key = prefix + k
    if (isObj(v) && !prefix) flatten(v, `${key}.`, out)
    else if (v !== null && typeof v === 'object') out[key] = JSON.stringify(v)
    else out[key] = v as Raw
  }
  return out
}

// --------------------------------------------------------------------------- types
export function toNumber(v: Raw): number | null {
  if (typeof v === 'number') return Number.isFinite(v) ? v : null
  if (typeof v !== 'string') return null
  let s = v.trim().replace(/[\s€$£%]/g, '')
  if (!s) return null
  if (/^-?\d{1,3}(,\d{3})+(\.\d+)?$/.test(s)) s = s.replace(/,/g, '') // 1,234.5
  else if (/^-?\d{1,3}(\.\d{3})+,\d+$/.test(s)) s = s.replace(/\./g, '').replace(',', '.') // 1.234,5
  else if (/^-?\d+,\d+$/.test(s)) s = s.replace(',', '.') // 3,5
  if (!/^[-+]?(\d+\.?\d*|\.\d+)(e[-+]?\d+)?$/i.test(s)) return null
  return Number(s)
}

// ISO dates (2026-11-27, 2026-11-27T10:00) and day-first dates (27.11.2026, 27/11/2026).
export function dateValue(s: string): number {
  const eu = /^(\d{1,2})[/.](\d{1,2})[/.](\d{4})/.exec(s)
  if (eu) return Date.UTC(+eu[3], +eu[2] - 1, +eu[1])
  return Date.parse(s)
}

function isDateLike(v: Raw): boolean {
  if (typeof v !== 'string') return false
  const s = v.trim()
  const shape = /^\d{4}-\d{1,2}-\d{1,2}([ T].*)?$/.test(s) || /^\d{1,2}[/.]\d{1,2}[/.]\d{4}/.test(s)
  return shape && !Number.isNaN(dateValue(s))
}

function detect(key: string, values: Raw[]): Column {
  const filled = values.filter((v) => v !== null && v !== undefined && String(v).trim() !== '')
  const share = (f: (v: Raw) => boolean) => (filled.length ? filled.filter(f).length / filled.length : 0)
  let type: ColType = 'text'
  if (share((v) => toNumber(v) !== null) >= 0.9) type = 'number'
  else if (share(isDateLike) >= 0.9) type = 'date'
  return { key, type, distinct: new Set(filled.map(String)).size }
}

function normalize(v: Raw, type: ColType): Cell {
  if (v === null || v === undefined) return null
  if (type === 'number') return toNumber(v)
  const s = String(v).trim()
  return s === '' ? null : s
}

// --------------------------------------------------------------------------- insights
const isIdColumn = (k: string) => /^id$/i.test(k) || /[_\s.-]id$/i.test(k) || /[a-z]Id$/.test(k)

export function compact(v: number): { value: number; unit?: string } {
  const r = (x: number) => Math.round(x * 10) / 10
  const a = Math.abs(v)
  if (a >= 1e9) return { value: r(v / 1e9), unit: 'B' }
  if (a >= 1e6) return { value: r(v / 1e6), unit: 'M' }
  if (a >= 1e4) return { value: r(v / 1e3), unit: 'k' }
  return { value: r(v) }
}

export const fmt = (v: number) => v.toLocaleString('en', { maximumFractionDigits: 2 })

export function analyze(ds: Dataset): { kpis: Kpi[]; charts: ChartSpec[] } {
  const nums = ds.columns.filter((c) => c.type === 'number' && !isIdColumn(c.key))
  const dateCol = ds.columns.find((c) => c.type === 'date')
  const catCol = ds.columns.find((c) => c.type === 'text' && c.distinct >= 2 && c.distinct <= 50)
  const metric = nums[0]
  const values = (key: string) => ds.rows.map((r) => r[key]).filter((v): v is number => typeof v === 'number')

  // KPIs: size of the data + headline numbers of the main metrics
  const kpis: Kpi[] = [{ label: 'Rows', ...compact(ds.rows.length), delta: 0 }]
  if (metric) {
    const v = values(metric.key)
    const sum = v.reduce((a, b) => a + b, 0)
    kpis.push({ label: `Total ${metric.key}`, ...compact(sum), delta: 0 })
    kpis.push({ label: `Average ${metric.key}`, ...compact(v.length ? sum / v.length : 0), delta: 0 })
  }
  if (nums[1]) kpis.push({ label: `Total ${nums[1].key}`, ...compact(values(nums[1].key).reduce((a, b) => a + b, 0)), delta: 0 })
  if (kpis.length < 4) kpis.push({ label: 'Columns', value: ds.columns.length, delta: 0 })

  const charts: ChartSpec[] = []
  const groupBy = (keyOf: (r: Row) => string | null) => {
    const m = new Map<string, number>()
    for (const r of ds.rows) {
      const k = keyOf(r)
      if (k === null) continue
      const add = metric ? r[metric.key] : 1
      if (typeof add === 'number') m.set(k, (m.get(k) ?? 0) + add)
    }
    return m
  }

  // 1. Trend: metric (or row count) over time, else metric by row
  if (dateCol) {
    const m = groupBy((r) => {
      const s = r[dateCol.key]
      if (s === null) return null
      return /^\d{4}-\d{1,2}-\d{1,2}/.test(String(s)) ? String(s).slice(0, 10) : String(s)
    })
    const data = [...m]
      .sort((a, b) => dateValue(a[0]) - dateValue(b[0]))
      .map(([label, value]) => ({ label, value: Math.round(value * 100) / 100 }))
    if (data.length > 1) charts.push({ kind: 'area', title: `${metric ? metric.key : 'Rows'} over ${dateCol.key}`, data })
  } else if (metric) {
    const data = ds.rows
      .slice(0, 200)
      .map((r, i) => ({ label: String(i + 1), value: r[metric.key] as number }))
      .filter((d) => typeof d.value === 'number')
    if (data.length > 1) charts.push({ kind: 'area', title: `${metric.key} by row`, data })
  }

  // 2. Breakdown: top 10 categories
  if (catCol) {
    const data = [...groupBy((r) => (r[catCol.key] === null ? null : String(r[catCol.key])))]
      .sort((a, b) => b[1] - a[1])
      .slice(0, 10)
      .map(([label, value]) => ({ label, value: Math.round(value * 100) / 100 }))
    charts.push({ kind: 'bar', title: `${metric ? `Total ${metric.key}` : 'Rows'} by ${catCol.key}`, data })
  }

  // 3. Distribution: histogram of a numeric column
  const histCol = nums[1] ?? nums[0]
  if (histCol) {
    const v = values(histCol.key)
    const min = Math.min(...v)
    const max = Math.max(...v)
    if (v.length > 1 && max > min) {
      const bins = 10
      const w = (max - min) / bins
      const counts = Array(bins).fill(0) as number[]
      for (const x of v) counts[Math.min(bins - 1, Math.floor((x - min) / w))]++
      const short = (x: number) => (compact(x).value + (compact(x).unit ?? '')).toString()
      charts.push({
        kind: 'hist',
        title: `Distribution of ${histCol.key}`,
        data: counts.map((value, i) => ({ label: `${short(min + i * w)}–${short(min + (i + 1) * w)}`, value })),
      })
    }
  }

  return { kpis: kpis.slice(0, 4), charts }
}
