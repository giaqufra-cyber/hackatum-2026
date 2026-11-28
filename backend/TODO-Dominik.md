# TODO — Dominik (backend)

Do them in this order. Tick `[x]` when done and push.
Deadlines: MVP end-to-end **Sat 22:00** · feature freeze **Sun 06:00**.

## Now: low-poly trees
1. [ ] **Low-poly converter.** Turn one scanned `.glb` (~20 MB, bark + leaves) into a light model, target **< 1 MB**. E.g. gltf-transform (`simplify` + `draco`) or Blender (Decimate).
   *Done when:* `2023-01-09_tum_campus_000032_realistic.glb` loads in the app in under 2 s.
2. [ ] **Batch command.** `flask make-lowpoly` converts every model in `backend/data/` and stores the path on the tree.
3. [ ] **Serve it.** `GET /trees/<id>/model` returns the low-poly version by default; `?lod=full` for the original.
4. [ ] **Stop committing `backend/trees.db`.** Add it to `.gitignore`; everyone rebuilds it with `flask import-csv` (avoids merge conflicts).

## Then: the gift game (needed by Lukas)
5. [ ] **Gifts:** `POST /trees/<id>/gifts` with a note (required). Server sets two secret fields: `bloom_at` (random, 0–48 h) and `side` (N/E/S/W).
6. [ ] **Find:** `POST /trees/<id>/find` with `lat, lon, heading`. Works only within 15 m, after `bloom_at`, max 1 find per user per week. Returns the note + a code.
7. [ ] **Redeem:** `POST /shops/<id>/redeem {code}`. Code lives 30 min once shown.
8. [ ] **Community cap:** max 30 members per tree; when full, return the nearest tree with space.
9. [ ] **Demo tree** at the pitch room (Boltzmannstraße 3, Garching) + 3 preloaded notes.

## Last
10. [ ] **Care tips:** daily Open-Meteo call (rain last 7 days, ET0, gusts) → one tip per tree. See `sources/06-weather-data.md`.
11. [ ] **Public URL** for the demo (tunnel), test from a phone on mobile data.
