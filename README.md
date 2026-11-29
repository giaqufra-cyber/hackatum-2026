<div align="center">

# Unterm Baum

### Small joys, under Munich’s trees

**A Flutter app for iOS and Android**

**HackaTUM 2026 · Technical University of Munich**  
**City of Munich challenge · Happy Vibes Munich**

<img src="statics/screenshots/munich_bg1.jpeg" alt="Munich’s skyline and the towers of the Frauenkirche above a canopy of autumn trees" width="850">

[The experience](#the-experience) · [Munich in the details](#munich-in-the-details) · [Three ways to give back](#three-ways-to-give-back) · [Run locally](#run-locally) · [Developer guide](#developer-guide) · [Data and citation](#data-and-citation)

</div>

## The experience

A walk through Maxvorstadt, a chestnut tree on the corner, a note from someone you’ve never met. **Unterm Baum** gives those small moments a place in the city. Find a nearby tree, learn its story, and adopt it. Come back to see who else cares for it, and leave a few kind words for the next person who stops by.

<table>
  <tr>
    <th align="center" width="33%">Find a tree nearby</th>
    <th align="center" width="33%">Explore its profile</th>
    <th align="center" width="33%">Chat with your tree</th>
  </tr>
  <tr>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2020.05.46.png" alt="The Munich map highlights Kathi the Chestnut near the visitor" width="240"></td>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2021.04.11.png" alt="Kathi the Chestnut’s profile shows a sunny Easter scene with a bunny and an egg basket" width="240"></td>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2020.08.11.png" alt="Walburga the Robinia greets her adopter in the tree profile" width="240"></td>
  </tr>
</table>

Each person can adopt one tree, and each tree can have many adopters. On a visit, you can leave a note, record an act of care, or hang a gift. The next person who opens the tree can find what the neighborhood has left behind.

```mermaid
flowchart LR
    A["Find a nearby tree"] --> B["Meet and adopt it"]
    B --> C["Leave a note, a gift, or an act of care"]
    C --> D["Another visitor finds it"]
    D --> E["They leave something for the next person"]
    E --> D

    classDef walk fill:#edf3e7,stroke:#67845e,color:#203723
    classDef share fill:#f9efd8,stroke:#b68532,color:#3e2c14
    class A,B walk
    class C,D,E share
```

## Munich in the details

Kathi the Chestnut can trade her snowy Christmas scene for a tiny **Biergarten**, complete with benches, steins and Bavarian diamond banners. A **Brezn** is one of the gifts a visitor can hang for someone else. The 3D generator also includes feathered masks for **Fasching** and glowing paper lanterns for **Sankt Martin**. Alongside the seasons and live weather, these details give people a reason to see what their tree looks like on another day.

<table>
  <tr>
    <th align="center" width="33%">Christmas</th>
    <th align="center" width="33%">Oktoberfest</th>
    <th align="center" width="33%">Halloween</th>
  </tr>
  <tr>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2020.06.04.png" alt="Kathi in Christmas mode with baubles, snow and wrapped gifts" width="240"></td>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2020.06.22.png" alt="Kathi in Oktoberfest mode with a small Biergarten beneath the tree" width="240"></td>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2020.06.44.png" alt="Kathi in Halloween mode with rain and a patch of jack-o’-lanterns" width="240"></td>
  </tr>
</table>

## Three ways to give back

Leave a charming message for the next visitor, record an act of care for the tree, or hang a gift like a Brezn for someone to find.

<table>
  <tr>
    <th align="center" width="33%">Leave a charming message</th>
    <th align="center" width="33%">Record an act of care</th>
    <th align="center" width="33%">Hang a Brezn for someone</th>
  </tr>
  <tr>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2020.07.16.png" alt="A visitor writes Have a lovely day for the next person at Kathi’s tree" width="240"></td>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2020.07.23.png" alt="Care screen with options to water the tree or clean its tree pit" width="240"></td>
    <td align="center"><img src="statics/screenshots/Simulator%20Screenshot%20-%20iPhone%2017%20-%202026-11-28%20at%2020.12.18.png" alt="Gift screen with Brezn and coffee choices for Walburga’s visitors" width="240"></td>
  </tr>
</table>

## See Unterm Baum in action

Follow a visit from finding a tree to exploring its community.

https://github.com/user-attachments/assets/c777a4c8-a6df-43d0-81e0-770c3b2cc147

## The city at a glance

This map shows the actual trees in our dataset across Munich and Garching.

<p align="center">
  <img src="statics/screenshots/Screenshot%202026-11-28%20at%2020.15.37.png" alt="Tree density heat map across Munich’s neighborhoods" width="850">
</p>

Open the [interactive tree map](backend/data/TreeML_1510_100m_map.html) in a browser to explore the markers, switch on the heat map, or simulate a visit by clicking the map. Save the HTML locally if you’re viewing this README on GitHub.

## Run locally

You’ll need Python 3 and the Flutter SDK. The screenshots above were taken on an iPhone simulator, which requires Xcode and an iOS simulator runtime. Chrome is also available as a Flutter target.

**Terminal 1 · Flask** (from the repository root)

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python app.py
```

Leave Flask running at `http://localhost:5001`. The repository includes a populated SQLite database at `backend/trees.db`.

**Terminal 2 · Flutter** (from the repository root)

```bash
cd frontend
open -a Simulator
flutter pub get
flutter run
```

Select the iPhone simulator if Flutter lists several devices. For Chrome, skip `open -a Simulator` and use `flutter run -d chrome`. Create an account to try the shared map, adoption and gifts. Guest mode has its own demo trees.

The app uses `http://localhost:5001` by default. On an Android emulator, run `flutter run --dart-define=API_URL=http://10.0.2.2:5001`.

**On a real iPhone,** run `./run_iphone.sh` from the repository root instead of both terminals. It starts Flask so the phone can reach it over Wi-Fi and runs the app on the connected iPhone. Use `./run_iphone.sh --tunnel` when the phone can't reach your Mac on the network.

**Optional integrations.** Set `ANTHROPIC_API_KEY` in the backend terminal before starting Flask to enable chat with your adopted tree. Live weather uses Open-Meteo and needs an internet connection. The gift flow simulates payment and shop redemption for the hackathon.

## Developer guide

```mermaid
flowchart LR
    A["Flutter app"] -->|"HTTP / bearer token"| B["Flask API"]
    B --> C[("SQLite")]
    B --> D["Procedural GLB generator"]
    B --> E["Open-Meteo"]
    B --> F["Anthropic · optional tree chat"]

    classDef core fill:#edf3e7,stroke:#67845e,color:#203723
    classDef integration fill:#f9efd8,stroke:#b68532,color:#3e2c14
    class A,B,C,D core
    class E,F integration
```

| Where | What’s there |
| --- | --- |
| [`frontend/lib/`](frontend/lib/) | Flutter screens, map, authenticated API client and tree interactions |
| [`backend/app.py`](backend/app.py) and [`backend/db.py`](backend/db.py) | Flask routes and SQLAlchemy models |
| [`backend/scripts/stylize.py`](backend/scripts/stylize.py) | On-demand 3D tree generation, including seasons and festival scenes |
| [`backend/API.md`](backend/API.md) | Endpoints, model parameters, setup options and admin tools |

## Data and citation

- [TreeML-Data · Springer Nature Figshare collection](https://springernature.figshare.com/collections/TreeML-Data_a_multidisciplinary_and_multilayer_urban_tree_dataset/6788358) · [Dataset DOI](https://doi.org/10.6084/m9.figshare.c.6788358.v1)
- [Einzelbäume · Bavarian Surveying Administration](https://geodaten.bayern.de/opengeodata/OpenDataDetail.html?pn=einzelbaeume)

**TreeML reference**

Yazdi, H., Shu, Q., Rötzer, T., Petzold, F., & Ludwig, F. (2024). A multilayered urban tree dataset of point clouds, quantitative structure and graph models. *Scientific Data, 11*, 28. [doi:10.1038/s41597-023-02873-x](https://doi.org/10.1038/s41597-023-02873-x)
