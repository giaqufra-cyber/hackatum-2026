# hackaTUM 2026 — Starter kit

A working app skeleton so the team spends the 36 hours on the **idea**, not on setup.

| Folder | What | Stack |
| --- | --- | --- |
| `web/` | Demo app: animated KPI dashboard, data-driven 3D scene, Munich map, AI assistant, CSV/JSON data explorer | React 19 + Vite + TypeScript, Tailwind 4, React Three Fiber, Recharts, Framer Motion, Leaflet |
| `api/` | Backend with mock data + LLM chat (Anthropic or OpenAI, offline fallback) | FastAPI, pandas |
| `video/` | Demo video template: title, problem, screen recording, numbers, closing | Remotion (video in React) |
| `docs/` | Pitch script, Devpost template, demo checklist | Markdown |

## Tonight (15 minutes)

```bash
make install     # installs web, video and api
make dev         # http://localhost:5173  (API docs: http://localhost:8000/docs)
```

Keys `1`–`5` switch views in the app: handy during the live pitch. The **Data** tab (`5`) takes any CSV/JSON file by drag-and-drop and builds KPIs, charts and a sortable table, fully offline.

## Windows (no `make`)

Needs Node 20+, Python 3.10+, Git. Open two PowerShell windows inside the project folder:

```powershell
# Window 1: backend
cd api
python -m venv .venv
.venv\Scripts\Activate.ps1
pip install -r requirements.txt
uvicorn main:app --reload --port 8000
```

```powershell
# Window 2: frontend
cd web
npm install
npm run dev        # open http://localhost:5173
```

If PowerShell blocks `Activate.ps1`: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

## Friday, after the challenge is picked

1. **Brand**: change the 3 colors in `web/src/index.css` (`--color-brand`) and `PROJECT` / `TAGLINE` in `web/src/App.tsx`.
2. **Delete** the views you don't need (`tabs` in `App.tsx`). Keep the demo path short.
3. **Data**: replace `web/src/data/mock.ts` and the endpoints in `api/main.py` with the partner's API/data. Keep the mocks as fallback.
4. **AI**: put a key in `api/.env` (use the partner's free credits) and rewrite `SYSTEM_PROMPT`. Script the 2–3 live questions in `_scripted()` so the demo works even offline.
5. **3D**: `web/src/pages/Scene.tsx` turns a grid of numbers into animated 3D columns. Swap in machines, solar panels, districts, shelves…

## Demo video (Sunday 07:30)

1. Record the screen (macOS `Cmd+Shift+5`, or OBS) → save as `video/public/demo.mp4`.
2. Edit `video/src/content.ts` (texts, numbers, `hasDemo: true`, `demoSeconds`).
3. `make video` to preview, then `cd video && npm run render` → `video/out/demo.mp4`.
4. Upload to YouTube as *Unlisted* and paste the link on Devpost.

## Deploy (optional)

`make build` → drag `web/dist` onto Netlify (free) for a public link. Present the live demo **from your laptop** (`make dev`): it is the most reliable setup.

## Rules that win

- `main` always runs. Tag `demo-safe` after every stable milestone.
- Feature freeze Sunday 06:00.
- The demo never depends on Wi-Fi: mocks and scripted answers are your safety net.
