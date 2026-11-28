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

### Admin panel

A browser admin panel runs at **http://localhost:5001/admin**. It shows an overview of the data and lets admins manage users (create, reset passwords, grant/revoke admin, delete) and trees (search, edit, delete, download models). Only users with admin rights can sign in. It uses a normal browser login, not API tokens.

Give a user admin rights (creates the user with a password prompt if they don't exist yet):

```sh
flask --app app make-admin <username>
```

### Importing data

`flask --app app import-csv <file.csv>` loads a TreeML dataset CSV. Trees are matched by `treeID`, so re-running it updates existing trees instead of duplicating them. Any `.glb` file in `MODELS_DIR` named `<treeID>.glb` or `<treeID>_<suffix>.glb` (e.g. `..._realistic.glb`) is linked to its tree.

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
  "user": { "id": 1, "username": "alice", "is_admin": false }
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
{ "id": 1, "username": "alice", "is_admin": false }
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
    "notes": null, "owner_id": null, "has_model": false,
    "distance_m": 0.5
  }
]
```

### `GET /trees/<id>`

One tree with all fields, including `crown_profile` (about 7 KB).

**Response `200`:** same fields as the list, plus `crown_profile`.

**Errors:** `401` not logged in · `404` tree not found

### `GET /trees/<id>/model`

Download the tree's 3D model as a binary glTF file (`.glb`, content type `model/gltf-binary`). Check `has_model` first. Models are large (around 20 MB) and contain two meshes: bark and leaves.

**Errors:** `401` not logged in · `404` tree not found or tree has no model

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

## Errors

| Status | Meaning                                      |
|--------|----------------------------------------------|
| `400`  | Invalid or missing input                     |
| `401`  | Missing/invalid token, or wrong credentials  |
| `403`  | Logged in, but not allowed (e.g. not owner)  |
| `404`  | Resource not found                           |
| `409`  | Conflict (username already taken)            |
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
