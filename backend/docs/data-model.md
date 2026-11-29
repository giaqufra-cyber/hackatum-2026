# Data model

[Backend guide](README.md) · [HTTP API](http-api.md) · [Request flows](request-flows.md)

[`db.py`](../db.py) defines thirteen tables. Integer primary keys identify app records. `trees.tree_code` is a separate, nullable, unique dataset identifier. Use `trees.id` in HTTP routes and `tree_code` for dataset imports.

## Trees, people, and communication

```mermaid
erDiagram
    USERS o|--o{ TREES : owns
    TREES o|--o{ USERS : adopted_by
    TREES ||--o{ MESSAGES : carries
    USERS ||--o{ MESSAGES : authors
    USERS o|--o{ MESSAGES : receives
    TREES ||--o{ TREE_MEMORIES : remembers
    USERS ||--o| TREE_MEMORIES : shares
    TREE_MEMORIES ||--o{ NUDGE_RESPONSES : receives
    USERS ||--o{ NUDGE_RESPONSES : records
    USERS ||--o{ USER_PROFILES : has
    TREES ||--o{ USER_PROFILES : learns
    TREES ||--o{ TREE_POSTS : authors
    TREE_POSTS ||--o{ TREE_POST_READS : has
    USERS ||--o{ TREE_POST_READS : records
    TREES ||--o{ NOTIFICATIONS : concerns
    USERS ||--o{ NOTIFICATIONS : receives
    USERS ||--o{ NOTIFICATIONS : triggers
    MESSAGES o|--o{ NOTIFICATIONS : references
```

| Table | Columns and rules |
| --- | --- |
| `users` | `id`, unique `username`, `password_hash`, `is_admin`, `created_at`, nullable `adopted_tree_id → trees.id` and `adopted_at`. The single adoption field allows at most one adopted tree per user. |
| `trees` | `id`, `tree_code`, `project_id`, `type` (botanical name), `notes`, nullable `owner_id → users.id`, `age`, `introduction`, `neighborhood`, measurement fields, JSON `crown_profile`, and `model_path`. |
| `messages` | `id`, required `tree_id → trees.id`, required `author_id → users.id`, nullable `recipient_id → users.id`, `content` (1–280 characters), `created_at`. New messages always have a recipient. Rows with a null recipient are legacy public messages excluded from the app’s message list. |
| `tree_memories` | `id`, required `tree_id → trees.id`, unique required `user_id → users.id`, `summary` (up to 60 characters), `mood`, and `created_at`. Each user has at most one memory across all trees. |
| `nudge_responses` | Required `memory_id → tree_memories.id`, `user_id → users.id`, `action`, and `created_at`. The memory and user pair is unique. |
| `user_profiles` | Required `tree_id → trees.id`, `user_id → users.id`, `interests`, and `updated_at`. One profile per user and tree. |
| `tree_posts` | Required `tree_id → trees.id`, `activity`, `content`, and `created_at` for a tree-authored activity suggestion. |
| `tree_post_reads` | Required `post_id → tree_posts.id`, `user_id → users.id`, and `read_at`. One receipt per post and user. |
| `notifications` | `id`, required `user_id → users.id` (recipient), `actor_id → users.id`, `tree_id → trees.id`, nullable `message_id → messages.id`, `type`, `is_read`, and `created_at`. The event check requires a message for `new_message` and a null message for `new_adopter`. A recipient and message pair must be unique. |

Tree ownership records who created a tree. Adoption records who looks after it. Many users may adopt one tree, including a tree that has no owner.

## Gifts and claims

```mermaid
erDiagram
    TREES ||--o{ GIFTS : holds
    USERS o|--o{ GIFTS : gives
    GIFTS ||--o{ NOTE_READS : has
    USERS ||--o{ NOTE_READS : reads
    GIFTS ||--o{ NOTE_NOTIFICATIONS : triggers
    USERS ||--o{ NOTE_NOTIFICATIONS : receives
    GIFTS ||--o| CLAIMS : has
    USERS o|--o{ CLAIMS : takes
```

| Table | Columns and rules |
| --- | --- |
| `gifts` | `id`, required `tree_id → trees.id`, nullable `author_id → users.id`, `tier`, `anonymous`, `note`, `pinned`, `created_at`, plus optional `item`, `shop_id`, `price_cents`, `care`, `report`, and a `has_photo` flag. The API validates the fields for each tier. |
| `note_reads` | `id`, required `gift_id → gifts.id`, required `user_id → users.id`, and `read_at`. A unique constraint on `(gift_id, user_id)` permits one read receipt per person and note. |
| `note_notifications` | `id`, required `gift_id → gifts.id`, required `user_id → users.id`, and `is_read`. There is one nearby alert per new community note and eligible adopter. Its delivery status is independent of the note read receipt. |
| `claims` | `id`, unique required `gift_id → gifts.id`, nullable `user_id → users.id`, unique `code`, `created_at`, `expires_at`, and nullable `redeemed_at`. A gift has at most one current claim. Expired unredeemed claims can be removed so the gift becomes available again. |

`shop_id` is a string from the app catalog. There is no shop table or shop account model. The backend stores a care photo flag, with no photo bytes or storage path in the gift record.

## Tree measurements and derived fields

| Group | Fields |
| --- | --- |
| Map position | `latitude`, `longitude` in WGS84 degrees, `altitude` in metres |
| Scan coordinates | `local_x`, `local_y`, `local_z` in metres |
| Dimensions | `height`, `dbh`, `crown_start_height`, `crown_diameter_max` in metres |
| Surface and volume | `crown_projection_area` in m², `total_volume`, `trunk_volume`, `crown_volume` in litres |
| Crown profile | JSON with `heights_m`, `azimuths_deg`, `radii_m` indexed by height and azimuth, and `outline_m` |
| Profile and model | Estimated `age` in years, `introduction`, `neighborhood`, and optional `model_path` relative to `MODELS_DIR` |

The API derives `adopter_count` from users’ adoption references and `has_model` from the presence of a linked model path. The procedural API can render a tree even when that flag is false. A user's `profile_picture_path` is derived from their ID and selects one of ten bundled images. Serialized timestamps use ISO 8601 UTC with a trailing `Z`.

## Deletion and retention

- Through the app’s ORM, deleting a tree clears users’ adoption references and removes the tree’s messages, memories, gifts, and notifications. Claims and note reads are removed with their gifts.
- Deleting a user retains trees they owned, gifts they gave, and claims they took, with those user references cleared. Authored and received messages, memories, note reads, and related notifications are removed.
- Deleting a message, including when a recipient reads it, removes its linked notification. Marking a notification as read leaves the message intact.
- The app enables SQLite foreign-key enforcement for connections. ORM relationships and database foreign keys define cascades. Direct SQLite connections need their own foreign-key setting.
- Chat memory reads show recent records only. Physical pruning runs for the relevant tree when background memory processing succeeds, with a 30-day cutoff. There is no scheduled purge.

## Schema upgrades

On startup [`app.py`](../app.py) calls `db.create_all()` followed by `upgrade_schema()`. The first creates missing tables. The second adds `messages.recipient_id`, `gifts.pinned`, and the message-recipient index when needed.

Older SQLite files missing the tree metadata columns use [`scripts/import_tree_metadata.py`](../scripts/import_tree_metadata.py). That script validates its 1,500-row CSV, backs up the configured SQLite file, and adds and populates `age`, `introduction`, and `neighborhood` in a transaction.
