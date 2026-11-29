# Unterm Baum backend

The backend gives the Flutter app a shared map, adoption state, tree scenes, messages, gifts, and optional tree conversations. Flask handles HTTP, SQLAlchemy maps the data, and SQLite is the local default. The browser admin panel is part of the same Flask application.

| Guide | What it covers |
| --- | --- |
| [HTTP API](http-api.md) | Authentication, endpoint catalog, response formats, and errors |
| [Data model](data-model.md) | Tables, foreign keys, constraints, and deletion behavior |
| [Request flows](request-flows.md) | Adoption, messages, gifts, model rendering, and chat |
| [Dataset scripts](dataset_script.md) | Existing tooling for generating and mapping tree datasets |

## Architecture

```mermaid
flowchart LR
    Flutter["Flutter app"] -->|"Bearer token"| Flask["Flask · app.py"]
    Browser["Admin browser"] -->|"Session cookie and CSRF"| Flask
    Flask --> ORM["SQLAlchemy"]
    ORM --> DB[("SQLite · trees.db")]
    Flask --> Scenes["Procedural GLB renderer"]
    Flask --> Weather["Open-Meteo"]
    Flask --> Chat["Anthropic"]
    Flask --> Assets["Local profile images and model files"]

    classDef core fill:#edf3e7,stroke:#67845e,color:#203723
    classDef services fill:#f9efd8,stroke:#b68532,color:#3e2c14
    class Flask,ORM,DB,Scenes core
    class Weather,Chat services
```

| Code | Responsibility |
| --- | --- |
| [`app.py`](../app.py) and [`auth.py`](../auth.py) | Startup, request authentication, tree routes, and CLI commands |
| [`db.py`](../db.py) and [`importer.py`](../importer.py) | Schema, spatial lookup, dataset import, and model paths |
| [`messages.py`](../messages.py), [`notifications.py`](../notifications.py), and [`gifts.py`](../gifts.py) | Community interactions and recipient or viewer permissions |
| [`presence.py`](../presence.py) and [`shops.py`](../shops.py) | Reported-location checks and the partner-shop catalogue |
| [`scripts/stylize.py`](../scripts/stylize.py), [`weather_scene.py`](../weather_scene.py), [`envelopes.py`](../envelopes.py), and [`gift_scene.py`](../gift_scene.py) | Tree geometry and optional scene objects |
| [`weather.py`](../weather.py), [`tree_chat.py`](../tree_chat.py), [`tree_memory.py`](../tree_memory.py), and [`tree_profiles.py`](../tree_profiles.py) | Weather, chat, memories, interests, and tree-authored suggestions |
| [`admin.py`](../admin.py) and [`templates/admin/`](../templates/admin/) | Browser administration |

## Run locally

From the repository root, use the backend’s Python environment or create one using Python 3.14, the version verified for this checkout.

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python app.py
```

Flask’s development server listens on `http://localhost:5001`. The repository includes a populated `backend/trees.db`. App startup creates missing tables and applies the small compatibility upgrades described in the [data model](data-model.md#schema-upgrades).

| Setting | Default or resolution | Purpose |
| --- | --- | --- |
| `DATABASE_URL` | SQLite at `backend/trees.db` | SQLAlchemy connection URL. Prefer an absolute SQLite path when using an alternate file. |
| `SECRET_KEY` | A built-in development value | Signs API tokens and admin sessions. Set a private value for any shared deployment. |
| `MODELS_DIR` | `backend/data/` | Directory for linked model files and the default root for exports. |
| `ANTHROPIC_API_KEY` | Optional. If unset, the app checks `backend/data/secrets/.key`. | Enables tree chat and memory classification. |
| Flask config `WEATHER_CACHE_SECONDS` | `600` | Controls successful weather response caching per server process. This is an app config key. |

The admin panel is available at `http://localhost:5001/admin/`. Run `flask --app app make-admin <username>` from `backend/` to grant admin access. The command prompts for a password when creating a new account.

## Maintenance commands

Run these commands from `backend/` with the virtual environment active.

| Command | Effect |
| --- | --- |
| `flask --app app seed` | Inserts one example tree. |
| `flask --app app import-csv <csv-path>` | Inserts or updates trees by `tree_code` and refreshes linked model paths. |
| `python scripts/import_tree_metadata.py` | Backs up the configured SQLite file and imports age, introductions, and neighborhood labels by tree code. It expects the 1,500-row metadata CSV. |
| `flask --app app link-models` | Refreshes associations between tree codes and model files. |
| `flask --app app export-cute --mode summer --detail low` | Writes the selected variant for each tree to `MODELS_DIR/stylized/` unless `--out` is supplied. Repeat `--mode` to select more variants. |
| `flask --app app suggest-activities` | Checks trees with interest profiles for eligible activity suggestions. `--force` bypasses the usual waiting time. |
| `flask --app app seed-demo` | Adds demo users and activity. `--reset` removes existing demo users and their content before reseeding. |

The running app uses the configured SQLite file. Check the file and its contents after merging a branch that changes `trees.db`. Git cannot merge individual rows in a binary database file.

## Tests

```bash
python -m unittest discover -s tests -v
```

Run from `backend/` in a fresh process. [`test_support.py`](../tests/test_support.py) selects a temporary SQLite database before the app loads. Tests cover adoption, messages, notifications, gifts, seasonal and weather models, chat, memory, and the metadata import. Tests that exercise external providers use mocks.
