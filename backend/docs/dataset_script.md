# Munich TreeML Dataset Scripts

Generate and visualize 1,500 TreeML tree profiles across Munich with a minimum spacing of 100 m. No application database, SQL export or previous selection JSON is required.

## Setup

Python 3.10+. Run the following commands from `backend/` in your virtual environment:

```bash
pip install numpy pandas scipy geopandas pyogrio "shapely>=2.1" pyproj requests xlsxwriter folium openpyxl
```

Expected folder structure:

```text
backend/
├── scripts/
│   ├── generate_treeml_excel.py
│   └── visualize_treeml_excel.py
└── data/
    └── 231025_TreeML_Dataset.csv
```

## 1. Generate the dataset

```bash
python scripts/generate_treeml_excel.py --csv-only
```

Output: `data/TreeML_1500_100m.csv`. Remove `--csv-only` to also generate `data/TreeML_1500_100m.xlsx` with provenance and summary sheets.

The script downloads and caches the Bavarian tree GeoPackage and Munich boundary in `data/tree_network_data/` on the first run. The regional GeoPackage is large. To reuse existing downloads:

```bash
python scripts/generate_treeml_excel.py --cache ~/Desktop/tree/tree_network_data --csv-only
```

Defaults: 1,500 unique profiles, 100 m minimum separation, random seed 42. Override with `--limit`, `--distance` or `--seed` if needed. Freeze the generated selection before integrating user data; rerunning the generator may change locations or IDs.

## 2. Visualize the dataset

```bash
python scripts/visualize_treeml_excel.py --input data/TreeML_1500_100m.csv
```

For native Excel, use `--input data/TreeML_1500_100m.xlsx` instead.

Output: `data/TreeML_1500_100m_map.html`, opened automatically in the browser. The map includes clickable tree metadata, a heatmap, a distance tool, a GPS proximity simulator (15 m by default), and a minimum-distance check. Blue markers retain original locations; green markers are relocated. CSV classification uses the original CSV in the same directory; Excel can use its provenance sheet. Unknown provenance is gray. Internet access is required for map tiles and browser libraries; no map API key is required.

## Data and constraints

- The generated CSV preserves all 1,169 original columns and their order, including `treeID`, species, height, trunk diameter and crown dimensions.
- Only `location.latitude` and `location.longitude` may change. Use these for GPS interactions, and `treeID` as the stable profile identifier.
- Original TreeML positions are retained where possible; conflicting or out-of-boundary trees are relocated to existing Bavarian tree detections. Final distances are validated before export.
- Relocated species and dimensions describe the original digital TreeML profile, not the physical host. Bavarian detections and pedestrian access are not field-verified. Local scan XYZ and altitude remain original.
- Neither script modifies the backend database. Use the generated CSV with the existing importer as appropriate.

## Sources

- [TUM TreeML dataset](https://doi.org/10.6084/m9.figshare.c.6788358.v1)
- [Bavaria Einzelbäume](https://geodaten.bayern.de/opengeodata/OpenDataDetail.html?pn=einzelbaeume)
- [Munich district boundaries](https://opendata.muenchen.de/dataset/vablock_stadtbezirke_opendata)
