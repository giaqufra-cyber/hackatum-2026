# hackaTUM starter — every command you need. Requires Node 20+ and Python 3.11+.
.PHONY: install dev api web video build check clean

install:            ## install everything (run tonight, not on Friday)
	cd web && npm install
	cd video && npm install
	cd api && python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
	@test -f api/.env || cp api/.env.example api/.env
	@printf "\n✅ Ready. Run: make dev\n"

dev:                ## backend :8000 + frontend :5173 together (Ctrl+C stops both)
	@trap 'kill 0' INT; \
	(cd api && .venv/bin/uvicorn main:app --reload --port 8000) & \
	(cd web && npm run dev) & \
	wait

api:
	cd api && .venv/bin/uvicorn main:app --reload --port 8000

web:
	cd web && npm run dev

video:              ## open Remotion Studio to edit the demo video
	cd video && npm run studio

build:              ## production build of the frontend (for Netlify/Vercel)
	cd web && npm run build

check:              ## pre-demo check: is everything alive?
	@curl -sf localhost:8000/api/health && echo " ← API ok" || echo "❌ API down: make api"
	@curl -sf -o /dev/null localhost:5173 && echo "web ok" || echo "❌ web down: make web"

clean:
	rm -rf web/node_modules web/dist video/node_modules video/out api/.venv
