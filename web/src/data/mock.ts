// Realistic demo data. Replace with the partner's API/data as soon as you have it.
// Rule: the demo must ALWAYS work, even offline -> keep this file as a fallback.

export type Kpi = { label: string; value: number; unit?: string; delta: number }
export type Point = { t: string; baseline: number; withUs: number }
export type Category = { name: string; value: number }
export type Place = { name: string; lat: number; lng: number; score: number }

export const kpis: Kpi[] = [
  { label: 'Time saved per case', value: 6.4, unit: 'min', delta: 0.72 },
  { label: 'Conversion', value: 18.3, unit: '%', delta: 0.21 },
  { label: 'Errors avoided / week', value: 142, delta: 0.35 },
  { label: 'Est. yearly impact', value: 1.8, unit: 'M€', delta: 0.0 },
]

export const timeseries: Point[] = Array.from({ length: 14 }, (_, i) => {
  const base = 120 + Math.round(Math.sin(i / 2) * 12) + i * 2
  return {
    t: `Day ${i + 1}`,
    baseline: base,
    withUs: Math.round(base * (0.55 - i * 0.012)),
  }
})

export const categories: Category[] = [
  { name: 'Step A', value: 42 },
  { name: 'Step B', value: 31 },
  { name: 'Step C', value: 18 },
  { name: 'Step D', value: 9 },
]

// Munich: Garching (venue), Marienplatz, Hauptbahnhof, Olympiapark, Ostbahnhof
export const places: Place[] = [
  { name: 'TUM Garching (hackaTUM)', lat: 48.2625, lng: 11.668, score: 98 },
  { name: 'Marienplatz', lat: 48.1374, lng: 11.5755, score: 81 },
  { name: 'Hauptbahnhof', lat: 48.1402, lng: 11.5586, score: 64 },
  { name: 'Olympiapark', lat: 48.1731, lng: 11.5466, score: 72 },
  { name: 'Ostbahnhof', lat: 48.1275, lng: 11.6047, score: 55 },
]

// Grid for the 3D scene (e.g. factory machines, roof panels, city districts)
export const grid3d: number[][] = Array.from({ length: 6 }, (_, x) =>
  Array.from({ length: 6 }, (_, z) => 0.4 + Math.abs(Math.sin(x * 1.3 + z * 0.7)) * 2.6),
)
