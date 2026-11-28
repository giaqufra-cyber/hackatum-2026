# TODO — Ramtin (final tree database)

Do them in this order. Tick `[x]` when done and push.
Deadlines: DB handed to Dominik **Sat 14:00** · MVP end-to-end **Sat 22:00**.

## 1. Agree the format (first 30 min)
1. [ ] **One row per tree**, CSV or GeoJSON, these columns:
   `id, source, source_id, lat, lon, species_latin, species_common, genus, height_m, dbh_m, crown_diameter_m, age_class, location_type, district, model_path, licence`
   - `age_class` = `young` (0–5 years, the city waters it) · `establishing` (about 5–12) · `mature`
   - `location_type` = `street` or `park`
2. [ ] **Show it to Dominik** so `flask import-csv` reads it as is.

## 2. Build it
3. [ ] **Merge** TreeML + the new datasets. Same tree = within ~3 m and same genus → keep one row, best data wins.
4. [ ] **Age class:** from planting year if a dataset has it, otherwise estimate from trunk diameter and mark `age_estimated = true`.
5. [ ] **Species lookup** (small table, top 10 species: Tilia, Acer, Aesculus, Platanus, Quercus…): drought tolerance (KLAM) and light need (GALK). See `sources/05-tree-care-and-watering.md`.

## 3. Pick the trees
6. [ ] **Mark our trees** (`selected = true`): public ground, not on a road edge, big and mature, **at least 300 m apart**.
7. [ ] **Young trees nearby:** for each selected tree, list young/establishing trees within 150 m (these get the watering tips).

## 4. Hand over
8. [ ] **Put the file in `backend/data/`** and check `flask import-csv` loads it without errors.
9. [ ] **Write source + licence** of every dataset in `sources/10-datasets.md`.
