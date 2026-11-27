# CLAUDE.md

Guidance for Claude Code (and humans) working in this repo.

## Purpose

Team project for **hackaTUM 2026**: 36 hours, judged on a live demo + pitch + short video.
**Demo-first**: every change should make the demo better or keep it safe. A polished, working
happy path beats breadth. If a feature won't be shown on stage, it probably shouldn't be built.

## Stack

- `web/`: React 19 + Vite 8 + TypeScript, Tailwind 4 (`@theme` tokens), Framer Motion, Recharts,
  React Three Fiber + drei, Leaflet / react-leaflet, lucide-react icons. Lint: `oxlint`.
- `api/`: FastAPI (single `main.py`), pandas, optional Anthropic / OpenAI SDKs, `.env` via python-dotenv.
- `video/`: Remotion demo-video template (edit only `video/src/content.ts`).
- `docs/`: pitch script, Devpost template, demo checklist.

## Folder map

```
api/main.py            all endpoints: /api/health, /api/kpis, /api/timeseries, /api/places, /api/chat
api/.env.example       copy to api/.env (never commit .env)
web/src/App.tsx        shell, sidebar, tab list, PROJECT/TAGLINE, keyboard shortcuts 1-5
web/src/index.css      brand color tokens (@theme)
web/src/data/mock.ts   offline mock data + types (also sample data for the Data tab)
web/src/lib/api.ts     fetch wrapper: every call falls back to mock data
web/src/lib/dataset.ts CSV/JSON parsing, column type detection, automatic KPIs/charts
web/src/components/    KpiCard (count-up animation)
web/src/pages/         Dashboard, Scene (3D), MapView, Assistant (AI chat), DataView (CSV/JSON drop)
web/vite.config.ts     dev server :5173, proxies /api -> :8000
video/src/content.ts   all texts/numbers/colors of the demo video
```

## Run

Needs Node 20+ and Python 3.10+.

**Mac / Linux**

```bash
make install   # once
make dev       # api :8000 + web :5173 (API docs: http://localhost:8000/docs)
make build     # production build of web/ (also the "is it broken?" check)
make check     # pre-demo health check
```

**Windows** (no `make`), two PowerShell windows:

```powershell
cd api; python -m venv .venv; .venv\Scripts\Activate.ps1; pip install -r requirements.txt
uvicorn main:app --reload --port 8000
```

```powershell
cd web; npm install; npm run dev     # http://localhost:5173
```

If `Activate.ps1` is blocked: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.
The web app works without the API (mocks), so frontend-only work needs just window 2.

Before committing: `cd web && npm run build && npm run lint` must pass.

## Conventions

- **`main` always runs.** Never push a broken build. Tag `demo-safe` after each stable milestone.
- **Mocks are the fallback.** Every new data source goes through `web/src/lib/api.ts` (or similar)
  with a mock in `web/src/data/mock.ts`; every API endpoint returns realistic data without the partner
  API; the AI chat has scripted answers. The demo must work with Wi-Fi off.
- **Small commits**, one idea each, with a clear message. Pull often; avoid long-lived branches.
- **No new heavy dependencies.** Use what's already installed (Recharts, R3F, Framer Motion, Leaflet,
  lucide, Tailwind). Ask before adding anything; prefer a few lines of code over a package.
- Match the existing style: cards are `rounded-2xl bg-white p-5 shadow-sm ring-1 ring-slate-200`,
  use `brand` / `brand-soft` / `ink` color tokens (not hard-coded hex), lucide icons.
- New view = new file in `web/src/pages/` + one entry in `tabs` in `App.tsx` (shortcut keys follow
  the tab order). Keep the demo path short: delete tabs you don't present.
- Secrets only in `api/.env`. Keep the backend in one file until it hurts.
- Feature freeze Sunday 06:00.

## Where to change things

| What | Where |
| --- | --- |
| App name + one-line pitch | `PROJECT` / `TAGLINE` in `web/src/App.tsx`; `<title>` in `web/index.html`; favicon `web/public/favicon.svg` |
| Colors | `--color-brand`, `--color-brand-soft`, `--color-ink` in `web/src/index.css`. Also hard-coded: `#ff5f00` in `web/src/pages/MapView.tsx` and `web/src/pages/Scene.tsx`; `brand` in `video/src/content.ts` |
| Data | `web/src/data/mock.ts` (frontend mocks) and endpoints in `api/main.py`; wire real calls in `web/src/lib/api.ts`, keep mocks as fallback. Partner API keys in `api/.env` (`PARTNER_API_BASE`, `PARTNER_API_KEY`) |
| AI prompt | `SYSTEM_PROMPT` in `api/main.py`; offline/scripted demo answers in `_scripted()`; keys/models in `api/.env` |
| Tabs / shortcuts | `tabs` array in `web/src/App.tsx` |
| 3D scene data | `grid3d` in `web/src/data/mock.ts`, rendering in `web/src/pages/Scene.tsx` |
| Map places | `places` in `api/main.py` + `web/src/data/mock.ts` |
| Data tab sample | `sampleRows` in `web/src/data/mock.ts`; chart/KPI heuristics in `analyze()` in `web/src/lib/dataset.ts` |
| Demo video | `video/src/content.ts`, recording at `video/public/demo.mp4` |
