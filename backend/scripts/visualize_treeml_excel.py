#!/usr/bin/env python3
"""Map an existing TreeML CSV/XLSX without changing any tree coordinates.
Run from backend: python scripts/visualize_treeml_excel.py
Dependencies: folium, openpyxl (XLSX only), pyproj.
"""
import argparse
import csv
import html
import json
import math
import sys
import webbrowser
from collections import Counter
from pathlib import Path

import folium
from folium.plugins import Fullscreen, HeatMap, MeasureControl
from pyproj import Geod

DATA = Path(__file__).resolve().parent.parent / 'data'
TILES = ('https://sgx.geodatenzentrum.de/wmts_basemapde/tile/1.0.0/'
         'de_basemapde_web_raster_farbe/default/GLOBAL_WEBMERCATOR/{z}/{y}/{x}.png')
COLORS = {'treeml': '#2563eb', 'bavaria': '#15803d', 'unknown': '#64748b'}
LABELS = {'treeml': 'Original TreeML positions', 'bavaria': 'Relocated Bavaria positions',
          'unknown': 'Assigned positions (source unknown)'}
FIELDS = {
    'id': ('treeID', 'source_tree_id', 'id'),
    'latitude': ('location.latitude', 'location.lat', 'latitude'),
    'longitude': ('location.longitude', 'location.long', 'longitude'),
    'species': ('botanical_name', 'botanical.name', 'species'),
    'height': ('treeHeight_m_', 'treeHeight(m)', 'height_m'),
    'width': ('crownDiameterMax_m_', 'crownDiameterMax(m)', 'crown_diameter_m'),
    'dbh': ('DBH_m_', 'DBH(m)', 'trunk_diameter_m'),
    'area': ('crownProjectionArea_m2_', 'crown_area_m2'),
}


def rows(path, sheet='TreeML'):
    """Read rows without coercing ID strings or loading the whole table into memory."""
    if path.suffix.lower() == '.csv':
        with path.open(encoding='utf-8-sig', newline='') as f:
            first = f.readline()
            if not first:
                raise ValueError(f'Empty CSV: {path}')
            sep = max((',', ';', '\t'), key=lambda d: len(next(csv.reader([first], delimiter=d))))
            f.seek(0)
            reader = csv.DictReader(f, delimiter=sep)
            for row in reader:
                yield row
    elif path.suffix.lower() == '.xlsx':
        from openpyxl import load_workbook
        wb = load_workbook(path, read_only=True, data_only=True)
        try:
            if sheet not in wb.sheetnames:
                if sheet == 'TreeML' and len(wb.sheetnames) == 1:
                    sheet = wb.sheetnames[0]
                else:
                    raise ValueError(f'Sheet {sheet!r} not found; available: {wb.sheetnames}')
            iterator = wb[sheet].iter_rows(values_only=True)
            header = next(iterator, None)
            if not header:
                raise ValueError(f'Empty worksheet: {sheet}')
            keys = [str(x).strip() if x is not None else '' for x in header]
            for row in iterator:
                yield dict(zip(keys, row))
        finally:
            wb.close()
    else:
        raise ValueError('Input must be a .csv or .xlsx file')


def text(v):
    return '' if v is None else str(v).strip()


def number(v):
    try:
        value = float(text(v).replace(',', '.'))
        return value if math.isfinite(value) else None
    except (ValueError, TypeError):
        return None


def read_trees(path, sheet='TreeML'):
    result = {}
    for line, row in enumerate(rows(path, sheet), 2):
        if line == 2:
            names = {str(k).strip().casefold(): k for k in row}
            cols = {field: next((names[a.casefold()] for a in aliases if a.casefold() in names), None)
                    for field, aliases in FIELDS.items()}
            for field in ('id', 'latitude', 'longitude'):
                if cols[field] is None:
                    raise ValueError(f'Missing required column {field}: expected {FIELDS[field]}')
        if not any(v is not None and v != '' for v in row.values()):
            continue
        val = lambda field: row.get(cols[field])
        uid = text(val('id'))
        lat, lon = number(val('latitude')), number(val('longitude'))
        if not uid or lat is None or lon is None or not (-90 <= lat <= 90 and -180 <= lon <= 180):
            raise ValueError(f'Invalid ID or GPS at row {line}; no partial map exported')
        if uid in result:
            raise ValueError(f'Duplicate tree ID: {uid}')
        result[uid] = dict(id=uid, latitude=lat, longitude=lon,
                           species=text(val('species')) or 'Unknown',
                           **{k: number(val(k)) for k in ('height','width','dbh','area')},
                           source='unknown')
    if not result:
        raise ValueError('No tree records found')
    return result


def classify(trees, path, original):
    """Read workbook provenance if available, otherwise compare to original CSV."""
    provenance = {}
    if path.suffix.lower() == '.xlsx':
        from openpyxl import load_workbook
        wb = load_workbook(path, read_only=True, data_only=True)
        try:
            has_sheet = 'Location provenance' in wb.sheetnames
        finally:
            wb.close()
        if has_sheet:
            for row in rows(path, 'Location provenance'):
                uid = text(row.get('source_tree_id'))
                if not uid:
                    continue
                if uid in provenance:
                    raise ValueError(f'Duplicate provenance ID: {uid}')
                provenance[uid] = row
    if provenance and set(provenance) != set(trees):
        raise ValueError('Workbook provenance does not match the IDs in the TreeML sheet')
    originals = read_trees(original) if original and not provenance else {}
    for uid, t in trees.items():
        if uid in provenance:
            p = provenance[uid]
            lat, lon = number(p.get('latitude')), number(p.get('longitude'))
            if lat is None or lon is None or abs(lat-t['latitude']) > 1e-8 or abs(lon-t['longitude']) > 1e-8:
                raise ValueError(f'Provenance coordinates disagree with TreeML sheet: {uid}')
            source = text(p.get('location_source')).lower()
            if source not in ('treeml','bavaria'):
                raise ValueError(f'Invalid location_source in provenance: {uid}')
            t['source'] = source
        elif uid in originals:
            old = originals[uid]
            same = (abs(t['latitude']-old['latitude']) <= 1e-9 and
                    abs(t['longitude']-old['longitude']) <= 1e-9)
            # Changed coordinates alone do not prove they came from Bavaria.
            # In the generated hybrid CSV this is the intended source; label as inferred.
            t['source'] = 'treeml' if same else 'bavaria'
    return bool(provenance), bool(originals)


def spacing(trees, threshold):
    """Exact WGS84 geodesic distance for all unordered pairs (no projection approximation)."""
    geod = Geod(ellps='WGS84')
    ts = list(trees.values())
    lon = [t['longitude'] for t in ts]; lat = [t['latitude'] for t in ts]
    minimum = math.inf; violations = 0; closest = None
    for i in range(len(ts)-1):
        n = len(ts)-i-1
        _, _, ds = geod.inv([lon[i]]*n, [lat[i]]*n, lon[i+1:], lat[i+1:])
        j = min(range(n), key=ds.__getitem__)
        if ds[j] < minimum:
            minimum = ds[j]; closest = (ts[i]['id'], ts[i+1+j]['id'])
        violations += sum(d < threshold-1e-7 for d in ds)
    return (minimum if math.isfinite(minimum) else None), violations, closest


def make_map(trees, output, radius, threshold, info, provenance, original):
    ts = list(trees.values()); counts = Counter(t['source'] for t in ts)
    species = Counter(t['species'] for t in ts)
    minimum, violations, closest = info
    m = folium.Map(location=[48.137, 11.575], tiles=None, zoom_start=12,
                   control_scale=True, prefer_canvas=True, max_zoom=22)
    folium.TileLayer(TILES, name='Germany official map', attr='© GeoBasis-DE / BKG, CC BY 4.0',
                     max_native_zoom=19, max_zoom=22).add_to(m)
    folium.FeatureGroup(name='No background', overlay=False, show=False).add_to(m)
    Fullscreen().add_to(m); MeasureControl(primary_length_unit='meters').add_to(m)
    m.fit_bounds([[min(t['latitude'] for t in ts), min(t['longitude'] for t in ts)],
                  [max(t['latitude'] for t in ts), max(t['longitude'] for t in ts)]], padding=(30,30), max_zoom=17)
    def esc(v): return html.escape(str(v), quote=True)
    def fmt(v, unit): return f'{v:.2f} {unit}' if v is not None else 'Not available'
    for source in ('treeml','bavaria','unknown'):
        subset = [t for t in ts if t['source'] == source]
        if not subset: continue
        name = LABELS[source] if provenance or source != 'bavaria' else 'Changed positions (Bavaria inferred)'
        features = []
        for t in subset:
            features.append({'type':'Feature','geometry':{'type':'Point','coordinates':[t['longitude'],t['latitude']]},
                             'properties':{'id':esc(t['id']), 'species':esc(t['species']), 'source':esc(name),
                                           'height':fmt(t['height'],'m'), 'width':fmt(t['width'],'m'),
                                           'dbh':fmt(t['dbh'],'m'), 'area':fmt(t['area'],'m²'),
                                           'lat':f"{t['latitude']:.9f}", 'lon':f"{t['longitude']:.9f}"}})
        folium.GeoJson({'type':'FeatureCollection','features':features}, name=f'{name} ({len(subset):,})',
            marker=folium.CircleMarker(radius=4, color=COLORS[source], weight=0, fill=True,
                                       fill_color=COLORS[source], fill_opacity=.85),
            tooltip=folium.GeoJsonTooltip(fields=['species','height'], aliases=['TreeML species','Height']),
            popup=folium.GeoJsonPopup(fields=['id','species','source','height','width','dbh','area','lat','lon'],
                aliases=['Tree ID','TreeML species','Location','Height','Crown width','Trunk diameter','Crown area','Latitude','Longitude'],
                localize=False)).add_to(m)
    heat = folium.FeatureGroup(name='Tree density heatmap', show=False).add_to(m)
    HeatMap([[t['latitude'],t['longitude']] for t in ts], radius=15, blur=17).add_to(heat)
    folium.LayerControl(collapsed=True).add_to(m)
    min_label = f'{minimum:.2f} m' if minimum is not None else 'N/A'
    legend = ''.join(f'<div style="color:{COLORS[k]}">● {counts[k]:,} {esc(LABELS[k] if provenance or k!="bavaria" else "changed (Bavaria inferred)")}</div>' for k in COLORS if counts[k])
    note = ('Location sources from workbook provenance.' if provenance else
            'Location sources inferred by comparing with original CSV.' if original else
            'No provenance available; all markers use gray.')
    panel = f'''<div style="position:fixed;top:12px;left:55px;z-index:9999;background:white;color:#172b27;padding:14px 16px;border-radius:10px;box-shadow:0 2px 12px #0003;max-width:290px;font:13px Arial">
      <div style="font-size:10px;font-weight:bold;letter-spacing:1px;color:#166534">MUNICH · TREEML</div>
      <h2 style="font-size:23px;margin:6px 0">{len(ts):,} trees</h2><div>{len(species)} species labels</div>
      <div style="margin:8px 0">Minimum distance: <b>{min_label}</b><br>Pairs below {threshold:g} m: <b style="color:{'#b91c1c' if violations else '#166534'}">{violations:,}</b></div>
      {legend}<p style="font-size:11px;color:#64748b">{esc(note)} Relocated profiles describe the original scanned tree, not necessarily the host.</p>
      <label><input type="checkbox" id="gps-toggle"> Simulate GPS by clicking map</label><div style="color:#64748b;font-size:11px;margin-top:5px">Interaction radius: {radius:g} m · no live GPS</div></div>'''
    m.get_root().html.add_child(folium.Element(panel))
    payload = json.dumps([[t['latitude'],t['longitude'],t['id'],t['species']] for t in ts], ensure_ascii=True).replace('<','\\u003c')
    js = f'''document.addEventListener('DOMContentLoaded',function(){{
      const map={m.get_name()}, trees={payload}, test=L.layerGroup().addTo(map), radius={radius};
      const toggle=document.getElementById('gps-toggle');
      map.on('click',function(e){{ if(!toggle.checked)return; test.clearLayers();
        const pos=e.latlng, nearest=trees.map(t=>[pos.distanceTo(L.latLng(t[0],t[1])),t]).sort((a,b)=>a[0]-b[0]);
        L.circle(pos,{{radius:radius,color:'#2563eb',fillOpacity:.12}}).addTo(test);
        L.circleMarker(pos,{{radius:5,color:'#2563eb',fillOpacity:1}}).addTo(test);
        const content=document.createElement('div'); const title=document.createElement('b');
        title.textContent=nearest.filter(t=>t[0]<=radius).length+' trees within '+radius+' m';content.appendChild(title);
        nearest.slice(0,5).forEach(t=>{{const d=document.createElement('div');d.style.marginTop='6px';d.textContent=t[0].toFixed(1)+' m · '+t[1][3]+' · '+t[1][2];content.appendChild(d);}});
        L.popup().setLatLng(pos).setContent(content).openOn(map);
      }});toggle.addEventListener('change',()=>{{if(!toggle.checked){{test.clearLayers();map.closePopup();}}}});
    }});'''
    m.get_root().script.add_child(folium.Element(js))
    output.parent.mkdir(parents=True, exist_ok=True)
    m.save(str(output))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--input', '--excel', '--csv', dest='input', type=Path, help='Existing CSV or XLSX')
    p.add_argument('--sheet', default='TreeML', help='Excel sheet name (default TreeML)')
    p.add_argument('--original', type=Path, help='Original TreeML CSV for location comparison')
    p.add_argument('--output', type=Path, help='Output HTML, default next to input')
    p.add_argument('--radius', type=float, default=15, help='GPS simulation radius in meters')
    p.add_argument('--min-distance', type=float, default=100, help='Spacing threshold to check, not enforce')
    p.add_argument('--no-open', action='store_true')
    a = p.parse_args()
    if not all(math.isfinite(v) and v>0 for v in (a.radius,a.min_distance)):
        p.error('Radius and minimum distance must be positive and finite')
    try:
        path = a.input or next((DATA / f for f in ('TreeML_1500_100m.xlsx','TreeML_1500_100m.csv') if (DATA/f).is_file()), None)
        if path is None:
            raise ValueError(f'No generated dataset in {DATA}; pass --input explicitly')
        if not path.is_file(): raise FileNotFoundError(path)
        original = a.original
        if original is None:
            candidate = path.parent / '231025_TreeML_Dataset.csv'
            if candidate.is_file() and candidate.resolve()!=path.resolve(): original=candidate
        if original and original.resolve()==path.resolve():
            raise ValueError('Original and assigned datasets must be different files')
        output = a.output or path.with_name(path.stem+'_map.html')
        if output.suffix.lower()!='.html' or output.resolve()==path.resolve() or (original and output.resolve()==original.resolve()):
            raise ValueError('Output must be a separate .html file')
        trees=read_trees(path,a.sheet)
        provenance, compared=classify(trees,path,original)
        print(f'Loaded {len(trees):,} trees from {path}',flush=True)
        print('Location sources:',dict(Counter(t['source'] for t in trees.values())),flush=True)
        info=spacing(trees,a.min_distance)
        print(f'Closest pair: {info[0]:.6f} m; {info[1]} pairs below {a.min_distance:g} m' if info[0] is not None else 'Only one tree; spacing not applicable')
        if info[2]: print('Closest IDs:',*info[2])
        make_map(trees,output,a.radius,a.min_distance,info,provenance,compared)
        print(f'Map: {output.resolve()}')
        if not a.no_open: webbrowser.open(output.resolve().as_uri())
    except (OSError,ValueError,ImportError,KeyError) as exc:
        print(f'Error: {exc}',file=sys.stderr); return 1
    return 0


if __name__=='__main__':
    sys.exit(main())
