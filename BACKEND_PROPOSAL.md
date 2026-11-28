# Backend proposal for Ratsch-Baum

The frontend now follows the Ratsch-Baum brief (v0.2) and runs entirely on mock
data in `frontend/lib/data/store.dart`. Every public method of `RatschStore`
maps to one endpoint below, so the screens don't change when we switch to HTTP.

Nothing in `backend/` was changed (see AGEND.md). These are suggestions.

## What the current backend has / lacks

| Exists | Gap for Ratsch-Baum |
|---|---|
| `Tree` (type, lat/lon, height, notes, owner) | Name, species/latin, age, district, `is_ratsch_baum` flag, thirsty state, community size |
| `Branch` 3D model | Not needed for the MVP (the app draws an illustration) |
| `trees_within()` radius search | Reuse for: partner shops ≤ 300 m, GPS check ≤ 15 m |
| Auth (register/login/token) | Fine as is. `Tree.owner_id` should become "adopted tree" on `User` (1 person = 1 tree) |
| — | Shops, gifts, claims, gatherings, reports, dashboard stats |

## Data model

```
User          + adopted_tree_id (FK trees, nullable), last_claim_at
Tree          + name, species, latin, age_years, district, place, story,
                thirsty (bool), selected (bool: is a Ratsch-Baum)
PartnerShop   id, name, kind (bakery|cafe|kiosk), address, lat, lon, items (JSON)
TreeShop      tree_id, shop_id, distance_m      -- precomputed, ≤ 300 m
Gift          id, tree_id, author_id (nullable = anonymous), tier (words|time|thing),
              note, created_at,
              item, shop_id, price_cents         -- thing
              care_action, report_type, photo_url -- time
Claim         code (unique), gift_id (unique), user_id, created_at, redeemed_at
CareReview    gift_id, user_id, confirm (bool)   -- peer validation, unique per user
Gathering     id, tree_id, kind, title, starts_at, host_id
GatheringRsvp gathering_id, user_id
```

Ornaments are derived: `count(gifts) + count(care gifts with ≥3 confirmations)`.
Lit up = ornaments ≥ 12.

## Endpoints

| Method & path | Frontend use (`RatschStore`) | Rules on the server |
|---|---|---|
| `GET /ratsch-trees?bbox=…` | `trees` for the map | Compact list: `id, lat, lon, ornaments, has_partner, thirsty, hanging`. ~3,000 rows; return everything or by bbox |
| `GET /ratsch-trees/<id>` | Tree profile | Includes shops, hanging gifts (**without notes**), latest notes, gatherings |
| `POST /me/adopt` `{tree_id}` | `adopt()` | One tree per user; moves the user out of the old community |
| `POST /trees/<id>/gifts` | `give()` | `thing`: tree must have a partner shop, item must be sold there, note required, payment mocked. `time`: body must carry `lat/lon` within 15 m, care needs a photo |
| `POST /trees/<id>/claims` `{gift_id, lat, lon}` | `take()` | Within 15 m; max 1 per user per 7 days; returns `code`, `expires_at` (+30 min) and the note |
| `POST /shops/<id>/redeem` `{code}` | `redeem()` | Statuses: ok / unknown / wrong_shop / already_redeemed / expired |
| `GET /shops/<id>/week` | Merchant view | Gifts linked to the shop in the last 7 days with claim state |
| `POST /gifts/<id>/reviews` `{confirm}` | `review()` | One review per user, not on your own gift |
| `GET/POST /trees/<id>/gatherings`, `POST /gatherings/<id>/rsvp` | Unterm Baum | Posting only when the tree is lit up |
| `GET /dashboard` | City dashboard | Gifts per district (7 days), % redeemed, notes, reports by type, active communities, lit trees, trees without partner |

Shop login for the merchant view can be a separate token per shop (mocked in the
frontend with a dropdown for now).

## Selection algorithm (one-off script)

`flask select-trees` CLI command:

1. Load OSM trees for Munich (`natural=tree` via Overpass) or the city register.
2. Keep trees on public ground (inside streets, squares, city parks polygons).
3. Drop trees too close to roads / on narrow pavements (buffer test).
4. Prefer large, old, healthy trees (score by height/age when known; mock otherwise).
5. Greedy ≥ 300 m spacing: sort by score, accept a tree if no accepted tree is
   within 300 m (use `trees_within`). Mark accepted ones `selected = true`.
6. Store the funnel counts so the app can show "How we picked them".

The frontend currently fakes the result with a 320 m hex grid
(`lib/data/geo.dart`, `selectRatschTrees`) and gets 2,974 trees.

## Thirst metric

Daily job: call a free weather API (e.g. Open-Meteo) for Munich; no rain in the
last 7 days → all trees `thirsty = true`; a watering gift sets it back to false.
