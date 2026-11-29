# HTTP API

[Backend guide](README.md) · [Data model](data-model.md) · [Request flows](request-flows.md)

Base URL for local development is `http://localhost:5001`. Paths use integer database IDs unless stated otherwise. Send JSON request bodies with `Content-Type: application/json`. Unless marked public, app routes require an `Authorization: Bearer <token>` header. The browser admin uses a separate session cookie.

## Accounts and connectivity

| Method and path | Access | Request and result |
| --- | --- | --- |
| `GET /` | Bearer | Health response `{"status":"ok"}`. |
| `POST /auth/register` | Public | Send `username` and `password` (at least 8 characters). Returns `201` with `{token, user}`. A duplicate username returns `409`. |
| `POST /auth/login` | Public | Send `username` and `password`. Returns `{token, user}`. Invalid credentials return `401`. |
| `GET /auth/me` | Bearer | Returns the signed-in user, including admin status, current adoption, and profile picture path. |
| `GET /static/profile_pictures/<filename>` | Public | Serves one of the bundled JPEGs named `profile_01.jpg` through `profile_10.jpg`. |

Tokens are signed using `SECRET_KEY` and have a maximum age of 365 days. Passwords are stored as PBKDF2 hashes. Clients sign out by discarding the token. CORS permits any origin and the `Authorization` and `Content-Type` request headers. Preflight requests do not require a token.

## Trees, adoption, and scenes

| Method and path | Request and result |
| --- | --- |
| `GET /trees` | Returns a list without crown profiles. Supports exact `type` filtering, a radius query with `lat`, `lon`, `radius` (metres), or a bounding box with `south`, `west`, `north`, `east`. All three radius fields activate radius search first. Radius results include `distance_m` and are sorted nearest first. |
| `GET /trees/<id>` | Returns the tree with its `crown_profile`, which may be null. |
| `POST /trees` | Send a JSON object with `type`, optionally `tree_code`, `project_id`, `notes`, measurement fields, and `crown_profile`. Sets the caller as owner and returns the created tree with `201`. |
| `DELETE /trees/<id>` | Owner or admin. Deletes the tree and returns `204`. |
| `POST /trees/<id>/adopt` | Returns `{user, tree}` with `201` for a new adoption, `200` if already adopted, or `409` if the caller has a different adopted tree. |
| `DELETE /trees/<id>/adopt` | Clears the matching adoption and returns `204`. Returns `404` if the caller has not adopted that tree. |
| `GET /trees/<id>/adopters` | Lists users who adopted the tree, oldest adoption first, with ID, username, timestamp, and profile picture path. |
| `GET /trees/<id>/model` | Returns a generated GLB. The response includes `X-Tree-Season`, `X-Tree-Mode`, and an `ETag`. A matching `If-None-Match` can return `304`. |

Tree responses include `id`, `tree_code`, `project_id`, `type`, `notes`, `owner_id`, `has_model`, `adopter_count`, and the [measurement fields](data-model.md#tree-measurements-and-derived-fields). The profile fields `age` (estimated integer years), `introduction` (AI-generated text), and `neighborhood` (approximate label) can each be null. Use `id` in follow-up requests. Resolve a user's `profile_picture_path` against the API origin to load their avatar.

### Scene parameters

| Parameter | Effect |
| --- | --- |
| `mode` | `spring`, `summer`, `autumn`, `winter`, `christmas`, `easter`, `oktoberfest`, `halloween`, `silvester`, `fasching`, `sankt_martin`. Omit to select the meteorological season in Munich local time. |
| `detail` | `low`, `medium`, or `high` (default). |
| `ground` | Ground tile is included by default. Pass `false`, `0`, or `no` to omit it. |
| `weather` | Optional sky overlay. Values are listed under [Weather and chat](#weather-and-chat). Omit for the tree scene without an added sky. |
| `intensity` | Weather strength, `0.6` by default. Use a number in `0..1`. The scene generator clamps values outside that range. |
| `time` | `morning`, `day`, `evening`, or `night`. Defaults to `day`. Legacy `night=true` takes effect when `time` is omitted. |
| `envelopes`, `personal`, `tree` | Counts of cream note, red personal-message, and green tree-post envelopes. Each is a nonnegative integer and their combined total may not exceed 3. |
| `birds` | Birds are included by default. Pass `false`, `0`, or `no` to omit them. |
| `gifts` | Up to six comma-separated items, oldest first. Supported values are `brezn`, `coffee`, `water`, and `beer`. |

The response body is binary with MIME type `model/gltf-binary`. Counts and item names are supplied by the caller. The model handler does not use them to read messages or create gifts.

## Messages and notifications

### Location and access

For trees with known coordinates, the server requires a position within **35 metres** to create or read a personal message, hang a gift, open a community note, claim a thing, or read a tree post. Send numeric `lat` and `lon` in the JSON body for POST requests, or as query parameters for GET requests. Missing, invalid, or distant coordinates cause protected actions to return `403`. The server evaluates the coordinates supplied by the client. Trees without finite coordinates bypass this presence check. [Implementation](../presence.py)

| Method and path | Request and result |
| --- | --- |
| `POST /trees/<id>/messages` | Send `{"content":"…","recipient_id":42,"lat":48.15,"lon":11.57}`. Author and recipient must be different users who adopted the same tree. Trimmed content must be 1–280 characters. Requires proximity. Returns the message with `201`. |
| `GET /trees/<id>/messages` | Adopters see their sent and received messages, newest first. A non-adopter gets `[]`. For received messages away from the tree, `content` is null and `locked` is true. Supply `lat` and `lon` to reveal them. Optional `after_id` limits results to higher message IDs. |
| `POST /messages/<id>/read` | Recipient and current adopter, within range. Include `lat` and `lon` in the body. Deletes the message and linked notification, returning `204`. |
| `DELETE /messages/<id>` | Author or admin. Deletes the message and returns `204`. |
| `GET /notifications` | Lists the caller’s notifications, newest first. Uses `limit` from 1 to 100 (default 50) and `unread=true\|false` (default false). |
| `POST /notifications/nearby` | Send `{"tree_id":546,"lat":48.07718,"lon":11.50850}` using a current location fix. Within 35 m of the caller’s current adopted tree, returns up to 20 unseen alerts for that tree, oldest first. Types are `new_message`, `new_note`, and `new_adopter`. Outside that radius or for any other tree, returns `[]`. |
| `POST /notifications/nearby/seen` | After displaying alerts, send `{"ids":[12,13],"note_ids":[7]}` with 1 to 20 IDs total. Use `note_ids` for `new_note` alerts. The two ID spaces are independent. Marks matching alerts for the caller and their adopted tree as seen and returns `204`. Safe to retry. |
| `GET /notifications/unread-count` | Returns `{unread_count}`. Optional filters are `tree_id` and `type=new_message\|new_adopter`. With both `tree_id` and `type=new_message`, also returns `unread_personal_count`, the number of unopened private messages for the caller at that tree. |
| `PATCH /notifications/<id>/read` | Marks one notification as read and returns it. A notification belonging to someone else returns `404`. |
| `POST /notifications/read-all` | Marks matching unread notifications as read. Accepts the same filters as `unread-count` and returns `{updated_count}`. |

The app uses nearby delivery in the foreground with live GPS and confirms alerts after the banner renders. A fetch interrupted before the banner appears leaves the alerts pending. A new community note (a `words` gift) alerts the tree’s current adopters other than its author. Its alert includes `gift_id` and omits the note text and author identity. Confirming the banner leaves the note available to open and leaves personal messages in the My tree unread count until the recipient opens them or they are deleted. Nearby delivery uses the reported coordinates for distance checks and does not store the caller’s location.

## Gifts, notes, and claims

| Tier | Fields for `POST /trees/<id>/gifts` |
| --- | --- |
| `words` | Nonempty `note`. Optional `pinned` boolean. |
| `time` | Send either `care` (`water` or `cleanPit`) with a truthy `has_photo` flag, or `report` (`fullBin`, `noise`, `crowding`, `damage`). `note` is optional. |
| `thing` | Nonempty `note`, `shop_id`, and `item` (`brezn`, `coffee`, `water`, or `beer`). Item price is set by the server. |

Notes accept up to 200 characters. All tiers accept `anonymous`, which hides the giver’s name and avatar in serialized gifts. The backend accepts a care photo flag without handling the image itself.

| Method and path | Request and result |
| --- | --- |
| `POST /trees/<id>/gifts` | Creates a gift within range and returns it with `201`. Include `lat` and `lon` in the body. |
| `GET /trees/<id>/gifts` | Lists gifts for the caller. Unpinned notes the caller already read are omitted. Sealed note text is returned as null. |
| `POST /gifts/<id>/read` | The tree's adopter opens a `words` note within range and records a read receipt. Include `lat` and `lon`. An already-read unpinned note returns `404`. |
| `PUT /gifts/<id>/pin` | Author or admin. Send `{"pinned":true}` or `{"pinned":false}` for a `words` note. |
| `GET /me/gifts` | Lists the caller’s gifts. |
| `GET /me/stats` | Returns `gifts_given`, `care_actions`, and `wall_posts`. `wall_posts` counts authored messages that still exist. |
| `POST /gifts/<id>/claim` | A current adopter within range takes a `thing` gift. Include `lat` and `lon`. Returns a claim with `201`. The code is valid for 30 minutes. An active claim returns `409`, and a claim within the caller’s seven-day cooldown returns `429`. |
| `GET /me/claims` | Lists the caller’s claims, including their codes. |
| `POST /me/claims/reset` | Demo helper. Moves the caller’s recent claim timestamps back past the cooldown, returning `204`. |
| `POST /claims/redeem` | Send `code` and `shop_id`. Business outcomes return `200` with `{status, claim}`. Status is `ok`, `unknown`, `wrong_shop`, `already_redeemed`, or `expired`. |
| `GET /shops/<shop_id>/gifts` | Lists `thing` gifts for a shop, newest first. `days` ranges from 1 to 365 and defaults to 7. |
| `GET /shops` | Returns the partner-shop catalogue and the items offered by each shop. |

The server releases expired, unredeemed claims before most gift requests, allowing those gifts to be claimed again. Redemption evaluates expiry directly. Payment and shop authentication are simulated. Claim and redemption use the normal bearer token, and redemption checks the shop ID.

## Weather and chat

| Method and path | Request and result |
| --- | --- |
| `GET /weather` | Returns weather for central Munich. Fields include `kind`, `intensity`, `temperature_c`, `wind_speed_kmh`, `is_day`, and UTC `observed_at`. Successful results are cached for 10 minutes by default. An upstream failure returns `502` with a JSON error. |
| `POST /trees/<id>/chat` | The caller must have adopted this tree. Send `messages` with `role` (`user` or `tree`) and `content`, oldest first, with a user message last. Optional `tree_name` and `weather` add context. Returns `{reply, refused}`. The server examines the last 40 entries and caps user messages at 500 characters. |
| `GET /trees/<id>/memories` | Adopters of the tree and admins only. Returns up to 50 memories from the last 14 days, newest first, with user identity, summary, mood, and timestamp. |
| `GET /trees/<id>/nudges` | Current adopter only. Returns eligible recent memories of other current adopters that this user has not answered or dismissed. |
| `POST /nudges/<id>/dismiss` | Dismisses an eligible memory suggestion and returns `204`. |
| `GET /trees/<id>/posts` | Returns recent tree-authored activity suggestions to adopters. Away from the tree, `content` is null and `locked` is true. Supply `lat` and `lon` to reveal content. |
| `POST /tree-posts/<id>/read` | Current adopter within range. Send `lat` and `lon` to reveal a tree-authored post and record the reader's receipt. |

Weather kind values are `clear`, `partlyCloudy`, `cloudy`, `fog`, `drizzle`, `rain`, `snow`, and `thunder`. Chat returns `503` when unavailable, including missing or invalid provider credentials.

## Browser admin

These routes return HTML, redirects, or model downloads. They use an admin session, and POST forms submit the session’s CSRF token.

| Method and path | Behavior |
| --- | --- |
| `GET /admin/` | Dashboard counts and common species. |
| `GET, POST /admin/login` and `POST /admin/logout` | Render or submit the login form and clear the admin session. |
| `GET, POST /admin/users` | List users or create a user. |
| `POST /admin/users/<id>/toggle-admin` | Toggle admin privileges for another user. |
| `POST /admin/users/<id>/password` | Reset a password. |
| `POST /admin/users/<id>/delete` | Delete another user. |
| `GET /admin/trees` | Tree search by code, species, or neighborhood via `q`, with pagination via `page`. |
| `GET, POST /admin/trees/<id>` | View tree detail or update species, project ID, notes, and measurement fields. |
| `GET /admin/trees/<id>/model` | Download a linked model by default or generate a stylized download with `style=cute`, `mode`, and `detail`. |
| `POST /admin/trees/<id>/delete` | Delete a tree. |
| `GET /admin/messages` and `POST /admin/messages/<id>/delete` | View, search, or delete messages, including private messages. The list accepts `q` and `tree_id`. |
| `GET /admin/notifications` | Inspect notifications using the `recipient`, `type`, and `read` filters. |

## Errors and a local example

Expect standard status codes, including `400` for invalid parameters, `401` for missing authentication, `403` for insufficient permissions, and `404` for missing or inaccessible resources. Most routes use Flask’s default HTML error responses. Handle status codes before decoding JSON. A `204` or `304` has no response body.

With the local backend running, register a new test account and use its token to fetch trees. Choose a unique local username before repeating the registration.

```bash
TOKEN="$(curl -fsS http://localhost:5001/auth/register \
  -H 'Content-Type: application/json' \
  --data '{"username":"backend-docs-demo","password":"local-demo-password"}' \
  | python -c 'import json, sys; print(json.load(sys.stdin)["token"])')"

curl -fsS -H "Authorization: Bearer $TOKEN" http://localhost:5001/auth/me
curl -fsS -H "Authorization: Bearer $TOKEN" \
  'http://localhost:5001/trees?lat=48.26&lon=11.67&radius=500'
```

The [original API reference](../API.md) has additional payload examples. The route behavior documented here follows the current implementations.
