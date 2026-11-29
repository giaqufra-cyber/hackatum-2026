# Tree API

REST API for urban trees: species, location, size measurements, a 3D crown profile and (for some trees) a full 3D model.

- **Base URL (local):** `http://localhost:5001`
- **Format:** JSON request and response bodies (`Content-Type: application/json`)
- **Auth:** Bearer tokens (see [Authentication](#authentication))

## Running the server

```sh
cd backend
source .venv/bin/activate        # fish: source .venv/bin/activate.fish
pip install -r requirements.txt
flask --app app import-csv data/231025_TreeML_Dataset.csv   # load the dataset (safe to re-run)
python app.py
```

| Env variable   | Default                    | Purpose                                                   |
|----------------|----------------------------|-----------------------------------------------------------|
| `DATABASE_URL` | `sqlite:///backend/trees.db` | SQLAlchemy database URL (e.g. a PostgreSQL URL)          |
| `SECRET_KEY`   | `dev-only-insecure-key`    | Signs auth tokens. **Set a random value outside local dev.** |
| `MODELS_DIR`   | `backend/data`             | Folder containing the `.glb` tree models                  |
| `ANTHROPIC_API_KEY` | `secrets/.key`        | Claude API key for `POST /trees/<id>/chat`. If unset, the key is read from `secrets/.key` in the repository root (git-ignored). Without a key the chat endpoint answers `503`; everything else works |

### Admin panel

A browser admin panel runs at **http://localhost:5001/admin**. It shows an overview of the data and lets admins manage users (create, reset passwords, grant/revoke admin, delete) and trees (search, edit, delete, download models). Only users with admin rights can sign in. It uses a normal browser login, not API tokens.

Give a user admin rights (creates the user with a password prompt if they don't exist yet):

```sh
flask --app app make-admin <username>
```

### Importing data

`flask --app app import-csv <file.csv>` loads a TreeML dataset CSV. Trees are matched by `treeID`, so re-running it updates existing trees instead of duplicating them. Any `.glb` file in `MODELS_DIR` named `<treeID>.glb` or `<treeID>_<suffix>.glb` (e.g. `..._realistic.glb`) is linked to its tree.

Run `flask --app app export-cute` from `backend/` to export eleven GLBs per tree into `MODELS_DIR/stylized/`. Each tree gets a `<treeID>_cute/` folder with a `<mode>.glb` file for every mode listed below. Trees without a dataset ID use `tree_<id>_cute/`. Repeat `--mode` to export selected variants, for example `--mode fasching --mode sankt_martin`. Use `--out <folder>` to set the destination, `--detail low|medium|high` to set polygon density (default `high`), and `--no-ground` to export the tree alone. The API generates models on request, so exporting to disk is optional.

After adding, renaming or deleting `.glb` files, run `flask --app app link-models`. It links new models and unlinks trees whose file is gone, without needing the CSV.

---

## Authentication

**Every endpoint requires a valid token except `POST /auth/register` and `POST /auth/login`.** Requests without a token, or with an invalid or expired one, get `401`.

Register or log in to receive a token, then send it on every request:

```
Authorization: Bearer <token>
```

Tokens are valid for 365 days. There is no logout endpoint: the client simply discards the token.

Deleting a tree additionally requires being its owner or an admin (`403` otherwise).

### `POST /auth/register`

Create an account. Returns a token directly, so no separate login is needed.

**Body**

| Field      | Type   | Required | Notes                    |
|------------|--------|----------|--------------------------|
| `username` | string | yes      | Must be unique           |
| `password` | string | yes      | At least 8 characters    |

**Response `201`**

```json
{
  "token": "eyJ1aWQiOjF9.Z0x...",
  "user": { "id": 1, "username": "alice", "is_admin": false, "adopted_tree_id": null, "adopted_at": null }
}
```

**Errors:** `400` missing field or password too short · `409` username taken

### `POST /auth/login`

**Body:** same as register.

**Response `200`:** same shape as register.

**Errors:** `400` missing field · `401` invalid username or password

### `GET /auth/me`

Returns the user the token belongs to.

**Response `200`**

```json
{ "id": 1, "username": "alice", "is_admin": false, "adopted_tree_id": 499, "adopted_at": "2026-11-28T04:13:50.997725Z" }
```

**Errors:** `401` missing, invalid or expired token

---

## Trees

### Data model

**Tree**

| Field                   | Type           | Notes                                                    |
|-------------------------|----------------|----------------------------------------------------------|
| `id`                    | int            | Database ID, use this in URLs                            |
| `tree_code`             | string \| null | Dataset `treeID`, e.g. `"2023-01-09_17_2_18_000000"`      |
| `age`                   | int \| null    | Estimated age in years |
| `introduction`          | string \| null | AI-generated personalized introduction |
| `neighborhood`          | string \| null | Approximate Munich neighborhood label |
| `project_id`            | string \| null | Scan project the tree belongs to                         |
| `type`                  | string \| null | Botanical name, e.g. `"Acer platanoides"`                |
| `latitude`, `longitude` | float \| null  | WGS84 degrees                                            |
| `altitude`              | float \| null  | Metres above sea level                                   |
| `local_x`, `local_y`, `local_z` | float \| null | Project-local scan coordinates (metres)          |
| `height`                | float \| null  | Tree height (m)                                          |
| `dbh`                   | float \| null  | Trunk diameter at breast height (m)                      |
| `crown_start_height`    | float \| null  | Height where the crown begins (m)                        |
| `crown_diameter_max`    | float \| null  | Widest crown diameter (m)                                |
| `crown_projection_area` | float \| null  | Crown area seen from above (m²)                          |
| `total_volume`, `trunk_volume`, `crown_volume` | float \| null | Litres                            |
| `notes`                 | string \| null |                                                          |
| `owner_id`              | int \| null    | User who created the tree; `null` for imported trees     |
| `has_model`             | bool           | Whether `GET /trees/<id>/model` has a 3D model           |
| `adopter_count`         | int            | How many users adopted this tree                         |
| `crown_profile`         | object \| null | Only on `GET /trees/<id>`, see below                     |
| `distance_m`            | float          | Only on radius searches                                  |

**Crown profile**

The crown's 3D shape, as radii measured outward from the trunk:

```json
{
  "heights_m":    [2, 4, 6, ..., 30],          // 15 horizontal slices, 2 m apart
  "azimuths_deg": [0, 5, 10, ..., 355],        // 72 directions around the trunk
  "radii_m":      [[0.203, 0.217, ...], ...],  // radii_m[slice][direction], metres
  "outline_m":    [3.79, 3.71, ...]            // overall crown outline per direction, metres
}
```

- Azimuth 0° = east, 90° = north, 180° = west, 270° = south. This is inferred from the dataset's column names and still needs to be verified against a model.
- A radius of `0` means the tree has no crown at that height (e.g. the 30 m slice of an 11 m tree). `null` means the value is missing in the dataset.
- Values are rounded to millimetres.

### `GET /trees`

List trees, without `crown_profile` (about 3,700 trees, so this response is roughly 2 MB).

**Query parameters** (all optional)

| Param    | Type   | Description                                              |
|----------|--------|----------------------------------------------------------|
| `type`   | string | Only trees with this exact botanical name                           |
| `lat`    | float  | Centre latitude for a radius search                      |
| `lon`    | float  | Centre longitude for a radius search                     |
| `radius` | float  | Search radius in metres                                  |
| `south`, `west`, `north`, `east` | float | Bounding box in WGS84 degrees (what a map shows) |

A radius search runs only when `lat`, `lon` **and** `radius` are all given. Results then include `distance_m` and are sorted nearest first. Trees without coordinates never appear in radius results. `type` can be combined with a radius search.

A bounding-box search needs all four of `south`, `west`, `north`, `east` (otherwise `400`) and returns the trees inside the box, edges included. Use it to load only the visible part of a map instead of all trees. It can be combined with `type`; it is ignored when a radius search is given.

**Examples**

```
GET /trees
GET /trees?type=Acer%20platanoides
GET /trees?lat=48.2625&lon=11.6681&radius=500
GET /trees?lat=48.2625&lon=11.6681&radius=500&type=Acer%20platanoides
GET /trees?south=48.14&west=11.55&north=48.15&east=11.57
```

**Response `200`**

```json
[
  {
    "id": 1,
    "tree_code": "2023-01-09_17_2_18_000000",
    "project_id": "2023-01-09_17_2_18",
    "type": "Acer platanoides",
    "latitude": 48.14887336, "longitude": 11.56263357, "altitude": 515.77,
    "local_x": -77.25, "local_y": 287.25, "local_z": 515.77,
    "height": 11.42, "dbh": 0.22,
    "crown_start_height": 1.9, "crown_diameter_max": 6.57, "crown_projection_area": 34.17,
    "total_volume": 2750.88, "trunk_volume": 2202.26, "crown_volume": 548.63,
    "notes": null, "owner_id": null, "has_model": false, "adopter_count": 0,
    "distance_m": 0.5
  }
]
```

### `GET /trees/<id>`

One tree with all fields, including `crown_profile` (about 7 KB).

**Response `200`:** same fields as the list, plus `crown_profile`.

**Errors:** `401` not logged in · `404` tree not found

### `GET /trees/<id>/model`

Download a stylized tree as a binary glTF model (`.glb`, content type `model/gltf-binary`). Every tree can be rendered from its available measurements and species. The `has_model` field tracks whether a source scan is available in the admin panel.

| Param | Values | Description |
|-------|--------|-------------|
| `mode` | `spring`, `summer`, `autumn`, `winter`, `christmas`, `easter`, `oktoberfest`, `halloween`, `silvester`, `fasching`, `sankt_martin` | Override the automatically selected season or select a festival style. |
| `detail` | `low`, `medium`, `high` (default) | Polygon density. |
| `ground` | `true` (default), `false` | Include the ground tile, with wildflowers in spring and snow in winter. |
| `weather` | `clear`, `partlyCloudy`, `cloudy`, `fog`, `drizzle`, `rain`, `snow`, `thunder` | Add an animated low-poly sky in the trees' style: clouds, sun or moon, falling rain or snow, fog, lightning. Same names as `kind` from `GET /weather`. Leave out for just the tree. |
| `intensity` | `0`–`1` (default `0.6`) | With `weather`: how hard it rains or snows (`intensity` from `GET /weather`). |
| `night` | `true`, `false` (default) | With `weather`: moon and stars instead of the sun. |
| `time` | `morning`, `day` (default), `evening`, `night` | With `weather`: the time of day. In the morning the sun is low and orange on the left (east, as the camera starts), in the evening on the right (west); at night a moon and stars. `night=true` is short for `time=night`. |
| `envelopes` | `0` (default) – `3` | Pin that many cream low-poly envelopes to the trunk: unread notes on the tree (for everyone). The app shows 1 for 1–2 unread, 2 for 3–5 and 3 for 6 or more. |
| `personal` | `0` (default) – `3` | Pin that many **red** envelopes (gold seal, "ONLY FOR YOU" written on the front): unread personal messages for you. Counted like `envelopes`; the red ones get the front spots. `envelopes` + `personal` is at most 3. |
| `gifts` | up to 6 of `brezn`, `coffee`, `water`, `beer`, comma-separated (oldest first) | Hang low-poly versions of the gifts waiting on the tree from its crown, each on a red string tied inside the leaves (or to a bare winter branch), clear of the crown and swinging gently. The app sends the items of the tree's hanging gifts. |
| `birds` | `true` (default) / `false` | Now and then a low-poly songbird or two (robin, blue tit, sparrow) flies in, sits on top of the crown for a while, looks around and flies off again, as part of the looping animation. Never in winter (`winter`, `christmas`). |

With `weather`, the file has extra nodes next to the `tree` node and one looping animation named `weather` (48 s); play it with `<model-viewer autoplay>`.

Without `mode`, the server uses Munich local time (`Europe/Berlin`) and meteorological seasons. Spring starts March 1, summer June 1, autumn September 1, and winter December 1. Festival styles are selected explicitly. The `X-Tree-Mode` header reports the exact variant and `X-Tree-Season` reports its base season.

Spring trees use new growth and blossoms on flowering species. Summer trees have fuller foliage. Autumn colours vary by species, and some trees carry fruit or berries. In winter, deciduous trees show forked bare branches and evergreens retain foliage with frost accents. Crown shape, dimensions, and individual variation come from the tree's measurements and its dataset ID. The models are in metres with Y up and the origin at the trunk base.

Christmas gives every tree a green canopy above snowy ground, with baubles and wrapped gifts. Easter adds painted eggs, an egg basket, and a bunny. Oktoberfest adds Bavarian diamond banners and a beer garden table with benches, steins, and a salted pretzel. Halloween adds bats, glowing jack-o'-lanterns, and headstones. Silvester (New Year's Eve) adds gold and silver star ornaments and sparklers around the winter tree. Fasching (Carnival) adds feathered masks and confetti to winter trees. Sankt Martin (Lantern Festival) hangs glowing paper lanterns on the autumn tree and along its base. With `ground=false`, the tree decorations remain visible.

```http
GET /trees/499/model
GET /trees/499/model?mode=summer&detail=high
GET /trees/499/model?mode=winter&ground=false
GET /trees/499/model?mode=oktoberfest
GET /trees/499/model?mode=silvester
GET /trees/499/model?mode=fasching
GET /trees/499/model?mode=sankt_martin
```

**Errors:** `400` unknown `mode` or `detail` · `401` not logged in · `404` tree not found

### Adoption

Every user can adopt **at most one** tree; a tree can be adopted by any number of users. The user's current adoption is in `adopted_tree_id` / `adopted_at` of `GET /auth/me` (timestamps are UTC). Deleting a tree un-adopts it for everyone.

#### `POST /trees/<id>/adopt`

Adopt this tree as the logged-in user. Adopting the tree you already adopted is a no-op.

**Response `201`** (`200` if already adopted):

```json
{
  "user": { "id": 1, "username": "alice", "is_admin": false, "adopted_tree_id": 499, "adopted_at": "2026-11-28T04:13:50.997725Z" },
  "tree": { "id": 499, "type": "Tilia cordata", "adopter_count": 3, "...": "..." }
}
```

**Errors:** `401` not logged in · `404` tree not found · `409` you already adopted a different tree (un-adopt it first)

#### `DELETE /trees/<id>/adopt`

Un-adopt this tree.

**Response:** `204` with an empty body

**Errors:** `401` not logged in · `404` you haven't adopted this tree

#### `GET /trees/<id>/adopters`

Users who adopted this tree, earliest first.

**Response `200`**

```json
[
  { "id": 1, "username": "alice", "adopted_at": "2026-11-28T04:13:50.997725Z" },
  { "id": 2, "username": "bob", "adopted_at": "2026-11-28T05:01:12.120000Z" }
]
```

**Errors:** `401` not logged in · `404` tree not found

### `POST /trees`

Create a tree. The logged-in user becomes the owner.

**Body:** `type` is required. Every other field from the [data model](#data-model) is optional, except `id`, `owner_id`, `has_model` and `distance_m`, which the server sets.

```json
{
  "type": "Pinus sylvestris",
  "latitude": 48.265,
  "longitude": 11.668,
  "height": 4.0,
  "dbh": 0.15
}
```

**Response `201`:** the created tree, in the same shape as `GET /trees/<id>`.

**Errors:** `400` missing body or `type` · `401` not logged in

### `DELETE /trees/<id>`

Delete a tree. Only the tree's owner or an admin can do this. Imported trees have no owner, so only admins can delete them.

**Response:** `204` with an empty body

**Errors:** `401` not logged in · `403` not the owner or an admin · `404` tree not found

---

## Being at the tree

Some things only work while you stand next to the tree, within **35 m**
(`presence.py`). The app sends where you are with those requests: `lat` and
`lon` in the JSON body, or as query parameters for `GET`.

| Request | Away from the tree |
|---|---|
| `POST /trees/<id>/messages` (leave a message) | `403` "Walk to the tree (within 35 m) to …" |
| `GET /trees/<id>/messages` | The messages waiting for you come with `"content": null, "locked": true`; the ones you wrote are unchanged |
| `POST /messages/<id>/read` | `403` |
| `POST /trees/<id>/gifts` (any gift, also notes) | `403` |
| `POST /gifts/<id>/read` (read a note) | `403` |
| `POST /gifts/<id>/claim` (take a gift) | `403` |

A missing or invalid position counts as away. The position comes from the
phone, so this checks what the app reports. Trees without a known location
(none in the real data) aren't checked.

## Errors

| Status | Meaning                                      |
|--------|----------------------------------------------|
| `400`  | Invalid or missing input                     |
| `401`  | Missing/invalid token, or wrong credentials  |
| `403`  | Logged in, but not allowed (e.g. not owner)  |
| `404`  | Resource not found                           |
| `409`  | Conflict (username already taken, already adopted a different tree, or gift already taken) |
| `429`  | Weekly limit reached (taking hanging gifts)  |
| `500`  | Server error                                 |

> **Note:** error responses are currently Flask's default **HTML** pages, not JSON. Clients should rely on the status code. The message text is in the HTML body.

## Example session (curl)

```sh
# Register and keep the token
TOKEN=$(curl -s -X POST localhost:5001/auth/register \
  -H 'Content-Type: application/json' \
  -d '{"username":"alice","password":"password123"}' | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')

# Create a tree
curl -X POST localhost:5001/trees \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"type":"Pinus sylvestris","latitude":48.265,"longitude":11.668,"height":4.0}'

# Find trees within 500 m
curl -H "Authorization: Bearer $TOKEN" 'localhost:5001/trees?lat=48.1489&lon=11.5626&radius=500'

# Download a tree's 3D model
curl -H "Authorization: Bearer $TOKEN" -o tree.glb localhost:5001/trees/546/model
```

## Chatting with a tree

### `POST /trees/<id>/chat`

Talk to the tree you adopted (other trees answer `403`). The reply is written by Claude (`claude-haiku-5-5`, set by `MODEL` in `tree_chat.py`) speaking as this tree, using its real measurements (species, height, trunk, crown, location). The endpoint is stateless: the app keeps the conversation and sends it with every request. Needs a token, and `ANTHROPIC_API_KEY` on the server.

**Request**
```json
{
  "messages": [
    { "role": "user", "content": "Hi! How old are you?" },
    { "role": "tree", "content": "Older than your bike, younger than the church." },
    { "role": "user", "content": "Do you like the rain?" }
  ],
  "tree_name": "Kathi",
  "weather": "0° · Overcast"
}
```

| Field | Description |
|-------|-------------|
| `messages` | The conversation so far, oldest first; `role` is `user` or `tree`. The last message must be from the user. Your messages can have at most 500 characters (the tree's earlier replies are shortened to 2000 instead); only the last 40 are used |
| `tree_name` | Optional: the name the app shows for the tree |
| `weather` | Optional: the current weather, so the tree can talk about it |

**Response `200`**
```json
{ "reply": "Love it! Every drop is a free drink for my roots.", "refused": false }
```
`refused` is `true` when the model declined to answer; `reply` then holds a short in-character line instead.

**Errors:** `400` invalid messages · `401` not logged in · `403` not your adopted tree · `404` tree not found · `502`/`503` the chat service failed or isn't configured (the message says which)

### What the tree learns, and what it suggests

After each chat reply, a small Claude call (in the background) updates what the tree knows about the person's **interests**: up to 8 short, general phrases like "board games" or "free on weekends". It keeps no quotes, names, health or other private details. There is one profile per person and tree (`tree_profiles.py`).

When the tree knows the interests of at least **2** of its adopters, and has learned something new since its last suggestion, it asks Claude for one activity several of them would enjoy. It then posts it for all of them, e.g. "I think some of you might enjoy a board game evening. Maybe you could meet up on Friday under my branches?". The post never names anyone or says who likes what. A tree posts at most once every **10 days**, and a post stays for 21 days. `flask suggest-activities [--force]` checks all trees right away.

| Request | |
|---|---|
| `GET /trees/<id>/posts?lat=…&lon=…` | The tree's posts for its adopters, newest first: `id`, `activity`, `content`, `read`, `created_at`. Away from the tree, `content` is `null` with `"locked": true`. |
| `POST /tree-posts/<id>/read` (body `lat`, `lon`) | Marks it read for you, at the tree (`403` away). Returns it with its text. It stays for the others. |

The model shows unread posts as **green** envelopes: `GET /trees/<id>/model?tree=1`, counted together with `envelopes` and `personal` (3 at most).

### What the tree remembers

After each chat reply, the server checks the user's latest message in the background (with a separate Claude call, see `tree_memory.py`). If it shares a strong emotion or a notable event, good or bad, the tree remembers it as a few words with a mood and a timestamp, e.g. `"job lost"` (negative) or `"passed exam"` (positive). Each user has at most one memory: something new replaces the old one. When the user chats with the same tree again, the tree knows their memory and may gently come back to it ("how are you holding up after the job news?"); it never sees other users' memories. Small talk is not stored, and messages are never stored verbatim. Self-harm or crisis messages are only stored as `"very hard time"`. Memories are deleted after 30 days.

#### `GET /trees/<id>/memories`

What the tree remembers from the last 14 days, newest first (at most 50). Only for users who adopted this tree, and admins.

**Response `200`**
```json
[
  { "id": 3, "tree_id": 499, "user_id": 1, "username": "alice",
    "summary": "job lost", "mood": "negative", "created_at": "2026-11-28T15:02:11Z" }
]
```

**Errors:** `401` not logged in · `403` you didn't adopt this tree · `404` tree not found

#### `GET /trees/<id>/nudges`

For a day (24 hours) after the tree remembers something, it suggests to the other adopters to write that person a few kind words (`negative`) or congratulations (`positive`). This lists those suggestions for you, newest first: what other adopters told **this** tree (memories stay with the tree they were told to) and who still adopt it, so you can leave them a message; not your own, and not ones you already answered. If there are several, the app picks one at random. The tree also knows them in the chat (`POST /trees/<id>/chat`), and may mention one by name when asked whether anyone could use some kindness. Leaving that person a message at this tree (`POST /trees/<id>/messages`) answers it automatically, and so does `POST /nudges/<memory_id>/dismiss`. When their memory is replaced by something new, it is suggested again. Only for users who adopted this tree.

**Response `200`**: memories as above, plus the person's `profile_picture_path`.

**Errors:** `401` not logged in · `403` you didn't adopt this tree · `404` tree not found

#### `POST /nudges/<memory_id>/dismiss`

"Not now": the tree stops suggesting this memory to you. Response `204`. **Errors:** `401` · `404` memory not found


All message endpoints require `Authorization: Bearer <token>`. A message hangs at a tree for **one** person: an adopter leaves it for another adopter of the same tree, and only the two of them ever see it (admins only in the admin panel). Once the recipient has read it, it is deleted. URLs use the internal integer tree `id`, not `tree_code`. Deleting a user deletes the messages they wrote and those left for them; deleting a tree deletes its messages. A missing `recipient_id` column is added to existing databases on startup. Messages from the old public wall (no recipient) are kept but no longer shown.

A message contains `id`, `tree_id`, `author_id`, `author_username`, `author_profile_picture_path`, `recipient_id`, `recipient_username`, `content` (1–280 characters after trimming) and `created_at` (UTC ISO 8601). The server determines the author from the token.

### `POST /trees/<id>/messages`

Request: `{"content": "Thanks for watering!", "recipient_id": 2}`. `recipient_id` is required and must be another adopter of this tree (ids from `GET /trees/<id>/adopters`). Only the recipient gets a `new_message` notification.

Response `201`:

```json
{"id": 1, "tree_id": 499, "author_id": 1, "author_username": "alice", "recipient_id": 2, "recipient_username": "bob", "content": "Thanks for watering!", "created_at": "2026-11-28T09:00:00Z"}
```

Errors: `400` invalid content or JSON, or `recipient_id` missing / yourself / not an adopter of this tree · `401` missing or invalid token · `403` you have not adopted this tree · `404` tree not found.

### `GET /trees/<id>/messages`

The messages at this tree that you left or that are for you, newest first, or `[]`. Only adopters read messages: if you have not adopted this tree, the list is always `[]`. Optional query parameter `after_id=<message id>` returns only messages with a larger id (the app polls this while you stand at a tree to check for new messages). Errors: `400` `after_id` is not an integer · `401` missing or invalid token · `404` tree not found.

### `POST /messages/<id>/read`

The recipient has read the message: it is deleted (with its notification). Returns `204`. Errors: `401` · `403` you are not the recipient, or you no longer adopt this tree · `404` message not found.

### `DELETE /messages/<id>`

Authors and admins may delete a message. Returns `204` with an empty body. Errors: `401` missing or invalid token · `403` not the author or an admin · `404` message not found.

```sh
# Set TOKEN to a valid login token, TREE_ID to an existing integer tree ID and
# BOB_ID to the user id of another adopter of that tree.
curl -X POST "localhost:5001/trees/$TREE_ID/messages" \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d "{\"content\":\"Have a lovely day!\",\"recipient_id\":$BOB_ID}"
curl -H "Authorization: Bearer $TOKEN" "localhost:5001/trees/$TREE_ID/messages"
curl -X POST -H "Authorization: Bearer $BOB_TOKEN" "localhost:5001/messages/$MESSAGE_ID/read"
curl -X DELETE -H "Authorization: Bearer $TOKEN" "localhost:5001/messages/$MESSAGE_ID"
```

## Gifts, claims and redeeming

Everything given to a tree is a gift. `words` is a note, `time` is a care action or a report, and `thing` is a prepaid item from a partner shop that hangs on the tree until someone takes it. Taking a thing creates a **claim** with a code (`RB-XXX-XXX`) valid for 30 minutes, and the shop marks the code as redeemed. Payment and shop login are mocked: any logged-in user can redeem, and `shop_id` is a shop id from the app's catalogue (`s1`, `s2`, …). All endpoints need a token. The tables are created on server startup.

**Gift**

| Field | Type | Notes |
|---|---|---|
| `id`, `tree_id` | int | |
| `tier` | string | `words`, `time` or `thing` |
| `note` | string \| null | Max. 200 characters. Sealed (`null`): a `thing`'s note for everyone except its giver and whoever took it; a `words` note for everyone (its author too) until it is pinned or they read it (see below) |
| `pinned` | bool | `words` only: a pinned note stays on the tree for everyone after they read it |
| `read` | bool | `words` only: you read it (only pinned notes are still listed for you then) |
| `author_username` | string \| null | `null` if `anonymous` |
| `anonymous`, `mine` | bool | `mine`: you gave it |
| `item`, `shop_id`, `price_cents` | | `thing` only. Items: `brezn` (150), `coffee` (280), `water` (150), `beer` (350) |
| `care`, `has_photo` | | `time` care action: `water` or `cleanPit` |
| `report` | | `time` report: `fullBin`, `noise`, `crowding` or `damage` |
| `created_at` | string | UTC ISO 8601 |
| `claim` | object \| null | Set once a `thing` was taken (see below) |

**Claim:** `code` (only for whoever took it, otherwise `null`), `mine`, `created_at`, `expires_at`, `redeemed_at` (`null` until redeemed). Endpoints that return a claim on its own also include its `gift`.

### `POST /trees/<id>/gifts`

```json
{"tier": "thing", "note": "Für dich!", "item": "brezn", "shop_id": "s1", "anonymous": false}
{"tier": "words", "note": "Servus, neighbour", "pinned": false}
{"tier": "time", "care": "water", "has_photo": true}
{"tier": "time", "report": "fullBin"}
```

Response `201`: the gift. Errors: `400` invalid input (`pinned` on anything but a `words` note, `words` and `thing` need a note, a care action needs `has_photo: true`, a time gift needs exactly one of `care`/`report`) · `404` tree not found.

### `GET /trees/<id>/gifts`

All gifts of a tree, newest first. Hanging things are the `thing` gifts with `claim: null`. Notes (`words`) you already read are no longer listed for you, unless they are pinned; others still see them until they read them too.

### `POST /gifts/<id>/read`

Opens a note (`words` gift) and returns it with its text. Each person reads a note once: afterwards it is gone from the tree **for them** (no longer listed for them), unless it is pinned. Everyone else, its author included, still finds it until they read it themselves. The note itself is never deleted and still counts for its author's stats. Only people who adopted the tree can read its notes. Errors: `403` you have not adopted this tree · `404` no such note, or you already read it.

### `PUT /gifts/<id>/pin`

Body `{"pinned": true}` or `{"pinned": false}`. The note's author (or an admin) pins or unpins it; returns the note. Once unpinned, it is gone for everyone who already read it. Errors: `400` missing or invalid `pinned` · `403` not the author · `404` no such note on the tree.

### `GET /me/gifts`

The gifts you gave, newest first.

### `GET /me/stats`

Counts for your profile: `{"gifts_given": 5, "care_actions": 2, "wall_posts": 3}`. `gifts_given` counts all your gifts (anonymous ones included), `care_actions` the care actions among them (reports don't count), `wall_posts` your messages on tree walls.

### `POST /gifts/<id>/claim`

Take a hanging thing. Only people who adopted the tree can take its gifts. Response `201`: the claim with its `code` and the `gift`, including the note. Errors: `400` not a thing · `403` you have not adopted this tree · `404` gift not found · `409` already taken · `429` you already took a gift in the last 7 days.

A code that runs out (30 minutes) without being redeemed is released: the claim is deleted, the gift hangs on the tree again (`claim: null`), and it no longer counts towards the weekly limit. Only redeemed codes, and codes still valid, count.

### `GET /me/claims`

The gifts you took, newest first (use it to show your code again, or to see if the shop redeemed it).

### `POST /claims/redeem`

Shop side. Body: `{"code": "RB-ABC-DEF", "shop_id": "s1"}`. Codes are case-insensitive and ignore spaces and dashes (`rb abc def` works).

Returns `200` with `{"status": ..., "claim": ...}`. `status` is `ok` (now redeemed), `unknown` (`claim` is `null`), `wrong_shop`, `already_redeemed` or `expired`. The claim includes its `code` and `gift`. Errors: `400` missing `code` or `shop_id`.

### `GET /shops/<shop_id>/gifts`

Things hung at a shop in the last `days` days (query parameter, default 7, 1–365), newest first, with their claim state. Codes stay hidden.

```sh
curl -X POST "localhost:5001/trees/$TREE_ID/gifts" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"tier":"thing","note":"Enjoy!","item":"coffee","shop_id":"s1"}'
curl -X POST -H "Authorization: Bearer $OTHER_TOKEN" "localhost:5001/gifts/$GIFT_ID/claim"
curl -X POST "localhost:5001/claims/redeem" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"code":"RB-ABC-DEF","shop_id":"s1"}'
```

## Notifications

Notifications are created only for new events after this feature is enabled. Starting
this version runs `db.create_all()` to add the `notifications` table; existing
users, trees, adoptions and messages are retained. No historical events are backfilled.

Each notification has an integer `id`, recipient `user_id`, triggering `actor_id`,
integer `tree_id`, optional `message_id`, event `type`, Boolean `is_read`, and a
UTC `created_at`. The response additionally includes `actor_username`, dataset
`tree_code`, and dynamically generated `title` and `body`. Deleting an associated
user, tree or message through the application also deletes its notifications.

- `new_message`: when a message is left at a tree, its recipient (another adopter)
  receives a notification (title `A message is waiting at your tree`). Reading
  or deleting the message removes the notification.
- `new_adopter`: when a user joins a tree, existing adopters receive a notification;
  the joining user does not. Repeating an existing adoption, failed adoption and
  disconnection produce none. A later rejoin is a new event.

Events and their notifications commit in the same transaction. Message and adoption
request and response formats are unchanged.

All notification endpoints require `Authorization: Bearer <token>`. A missing or
invalid token returns `401`. Recipients are always determined by the token; client
user IDs do not select a recipient. Fetching notifications never marks them read.

### GET /notifications

Returns a JSON array, newest first (descending creation time, then ID). Optional
`unread=true` filters to unread; `unread=false` is the default. Optional `limit`
defaults to 50 and must be an integer from 1 to 100. Invalid values return `400`.
An empty result is `[]`.

```sh
curl -H "Authorization: Bearer $TOKEN" 'http://localhost:5001/notifications?unread=true&limit=20'
```

```json
[
  {
    "id": 1, "type": "new_message", "user_id": 2,
    "actor_id": 8, "actor_username": "charlie", "tree_id": 1,
    "tree_code": "2023-01-09_17_2_18_000001", "message_id": 12,
    "title": "A message is waiting at your tree",
    "body": "charlie left a message for you at your tree.",
    "is_read": false, "created_at": "2026-11-28T11:00:00Z"
  }
]
```

For `new_adopter`, `message_id` is null, the title is `Your tree community is
growing`, and the body is, for example, `sophie joined your tree community.`

### GET /notifications/unread-count

```sh
curl -H "Authorization: Bearer $TOKEN" http://localhost:5001/notifications/unread-count
```

Response: `{"unread_count": 3}`.

Optional filters: `tree_id` (only that tree) and `type` (`new_message` or `new_adopter`). For example `?tree_id=499&type=new_message` counts the unread messages on tree 499; the app uses this for the badge and the envelopes on your adopted tree.

### PATCH /notifications/<notification_id>/read

Marks a recipient's notification read and returns its updated object with `200`.
Repeating the request is safe. A nonexistent notification or one belonging to a
different user returns `404`.

```sh
curl -X PATCH -H "Authorization: Bearer $TOKEN" http://localhost:5001/notifications/1/read
```

### POST /notifications/read-all

Marks the current user's unread notifications read and returns, for example,
`{"updated_count": 3}`. Repeating it returns a count of zero.

Takes the same optional `tree_id` and `type` filters, e.g. `?tree_id=499&type=new_message` to mark the messages on one tree read (the app does this when you open the tree's wall).

```sh
curl -X POST -H "Authorization: Bearer $TOKEN" http://localhost:5001/notifications/read-all
```

For Flutter, poll the list or unread-count every 5–10 seconds while the app is
active, and refresh on resume. Use the read endpoints after the user has viewed
notifications; a list refresh alone does not change read status.

## Current Munich weather

### `GET /weather`

Returns current weather for central Munich using [Open-Meteo](https://open-meteo.com/en/docs). Send a valid Bearer token. Answers are reused for 10 minutes (`WEATHER_CACHE_SECONDS` in the app config), and the caller's location is not used. Pass `kind`, `intensity` and `is_day` to `GET /trees/<id>/model` (`weather`, `intensity`, `night`) to show this weather on the tree.

**Response `200`**

```json
{
  "location": "Munich",
  "kind": "partlyCloudy",
  "intensity": 0,
  "temperature_c": 12.5,
  "wind_speed_kmh": 8.2,
  "is_day": true,
  "observed_at": "2026-11-28T12:00:00Z",
  "weather_code": 2,
  "source": "Open-Meteo"
}
```

`kind` is one of `clear`, `partlyCloudy`, `cloudy`, `fog`, `drizzle`, `rain`, `snow`, or `thunder`. The spelling matches the Flutter `WeatherKind` enum. `intensity` ranges from 0 to 1 and follows the app's existing WMO code mapping. The timestamp is the provider's current-data time in UTC.

**Errors:** `401` missing or invalid token · `502` provider unavailable, invalid response, or unknown weather code. A `502` returns `{"error": "Weather information is temporarily unavailable"}`; the server does not substitute a weather state.

```sh
curl -H "Authorization: Bearer $TOKEN" http://localhost:5001/weather
```

### Import tree metadata

Before starting the updated server against an existing database, run from `backend/`:

```sh
.venv/bin/python scripts/import_tree_metadata.py
```

The script reads `data/tree_metadata.csv`, backs up the configured SQLite database, and adds the metadata columns if needed. It validates all 1,500 records and imports them in a transaction. Set `DATABASE_URL` as for the server to use a different SQLite file. Repeating the import updates the same trees and creates a new backup.
