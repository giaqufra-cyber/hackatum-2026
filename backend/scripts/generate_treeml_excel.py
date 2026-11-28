#!/usr/bin/env python3
"""Generate a hybrid TreeML spreadsheet directly from source geodata.

Default: 1,500 unique complete TreeML profiles, 100 m minimum separation.
Retain original TreeML positions where possible; relocate conflicting trees to
real Bavarian tree detections within Munich. No JSON selection, SQL or map needed.

Python 3.10+. Install:
  pip install numpy pandas scipy geopandas pyogrio "shapely>=2.1" pyproj requests xlsxwriter

Place in backend/scripts/ and the original CSV in backend/data/.
Run: python scripts/generate_treeml_excel.py
"""
import argparse
import csv
import hashlib
import json
import math
import re
import sys
import tempfile
from pathlib import Path

import numpy as np
import pandas as pd
import geopandas as gpd
import pyogrio
import shapely
from shapely.geometry import box
from pyproj import Transformer, Geod, CRS
from scipy.spatial import cKDTree
import requests

METRIC = 'EPSG:25832'
GPS = 'EPSG:4326'
TO_METRIC = Transformer.from_crs(GPS, METRIC, always_xy=True)
TO_GPS = Transformer.from_crs(METRIC, GPS, always_xy=True)
GEOD = Geod(ellps='WGS84')
BAVARIA_URL = 'https://geodaten.bayern.de/odd/m/8/baeume3d/data/124028_baeume.gpkg'
BOUNDARY_URL = ('https://geoportal.muenchen.de/geoserver/gsm_wfs/ows?'
                'service=WFS&version=1.0.0&request=GetFeature&'
                'typeName=gsm_wfs:vablock_stadtbezirk&outputFormat=application%2Fjson&'
                'srsName=EPSG%3A4326')
PORTAL = 'https://geodaten.bayern.de/opengeodata/OpenDataDetail.html?pn=einzelbaeume'
TREEML_DOI = 'https://doi.org/10.6084/m9.figshare.c.6788358.v1'


def download(url, path, signature=None):
    path = Path(path)
    if path.exists():
        print(f'Using cached {path}', flush=True)
        return path
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + '.part')
    print(f'Downloading {url}\n  -> {path}', flush=True)
    try:
        with requests.get(url, stream=True, timeout=(20, 180), headers={'User-Agent': 'MunichTreeNetwork/1.0 (open geodata analysis)'}) as r:
            r.raise_for_status()
            total = int(r.headers.get('Content-Length') or 0)
            count = 0; last = 0
            with tmp.open('wb') as f:
                for chunk in r.iter_content(1024 * 1024):
                    if not chunk: continue
                    f.write(chunk); count += len(chunk)
                    if count - last >= 32 * 1024 * 1024:
                        print(f'  {count/1e6:.0f} MB' + (f' / {total/1e6:.0f} MB' if total else ''), flush=True)
                        last = count
            if total and not r.headers.get('Content-Encoding') and count != total:
                raise IOError(f'Incomplete download: {count} of {total} bytes')
        if signature:
            with tmp.open('rb') as f:
                if not f.read(len(signature)) == signature:
                    raise ValueError('Downloaded file is not the expected SQLite GeoPackage')
        else:
            obj = json.loads(tmp.read_text(encoding='utf-8-sig'))
            if obj.get('type') != 'FeatureCollection' or not obj.get('features'):
                raise ValueError('Boundary service did not return a nonempty GeoJSON FeatureCollection')
        tmp.replace(path)
    finally:
        tmp.unlink(missing_ok=True)
    return path


def norm(s): return re.sub(r'[^a-z0-9]', '', str(s).lower())


def read_treeml(path):
    # Use explicit delimiters and the same coordinate aliases as the working
    # treeml_map_munich.py. Detect the delimiter from the header, not the
    # data: TreeML is a very wide CSV with many empty/numeric columns.
    aliases = {
        'id': ('treeID', 'tree_id', 'id'),
        'latitude': ('location.lat', 'location.latitude', 'latitude', 'lat'),
        'longitude': ('location.long', 'location.longitude', 'location.lon', 'longitude', 'lon', 'lng'),
    }
    with Path(path).open('rb') as f:
        sample = f.read(65536)
    try:
        sample.decode('utf-8-sig')
        encoding = 'utf-8-sig'
    except UnicodeDecodeError as exc:
        # A multibyte UTF-8 character may straddle the sample boundary.
        encoding = 'utf-8-sig' if exc.start >= len(sample)-3 else 'cp1252'
    headers = []
    with Path(path).open(encoding=encoding, newline='') as f:
        header = f.readline()
    for sep in (',', ';', '\t'):
        names = next(csv.reader([header], delimiter=sep))
        keys = {norm(n) for n in names}
        score = sum(any(norm(n) in keys for n in options) for options in aliases.values())
        headers.append((score, len(names), sep, names))
    score, _, sep, names = max(headers, key=lambda h: (h[0], h[1]))
    if score != len(aliases):
        raise ValueError(f'Cannot detect TreeML ID and GPS columns in {path}. Detected delimiter {sep!r}; first 30 columns: {names[:30]!r}. Run: python -c "import pandas as pd; print(pd.read_csv(r\'{path}\', nrows=0).columns.tolist())"')
    try:
        df = pd.read_csv(path, sep=sep, dtype=str, encoding=encoding)
    except UnicodeDecodeError:
        df = pd.read_csv(path, sep=sep, dtype=str, encoding='cp1252')
    lookup = {norm(c):c for c in df.columns}
    def field(*names, required=False):
        for n in names:
            if norm(n) in lookup: return df[lookup[norm(n)]]
        if required: raise ValueError(f'Missing TreeML column; accepted names: {names}. First 30 actual columns: {list(df.columns[:30])}')
        return pd.Series([None]*len(df), index=df.index, dtype=object)
    print(f'TreeML CSV: delimiter={sep!r}, {len(df.columns):,} columns; GPS fields: '
          f'{next(lookup[norm(n)] for n in aliases["latitude"] if norm(n) in lookup)}, '
          f'{next(lookup[norm(n)] for n in aliases["longitude"] if norm(n) in lookup)}', flush=True)
    def numeric(*names):
        return pd.to_numeric(field(*names).astype(str).str.replace(',', '.', regex=False), errors='coerce')
    def string(*names): return field(*names).fillna('').astype(str).str.strip()
    ids = field(*aliases['id'],required=True).fillna('').astype(str).str.strip()
    dates = string('date','scan_date'); projects = string('projectID','project_id','project')
    uid = []
    for t,d,p in zip(ids,dates,projects):
        if not t: uid.append(''); continue
        if re.match(r'^\d{4}-\d{2}-\d{2}_',t): uid.append(t)
        elif re.match(r'^\d{4}-\d{2}-\d{2}_',p): uid.append(p+'_'+(t.zfill(6) if t.isdigit() else t))
        elif d and p: uid.append(f'{d}_{p}_{t.zfill(6) if t.isdigit() else t}')
        else: uid.append(t)
    dates = [d or (t[:10] if re.match(r'^\d{4}-\d{2}-\d{2}_',t) else None) for t,d in zip(uid,dates)]
    lat = pd.to_numeric(field(*aliases['latitude'],required=True).astype(str).str.replace(',','.',regex=False),errors='coerce')
    lon = pd.to_numeric(field(*aliases['longitude'],required=True).astype(str).str.replace(',','.',regex=False),errors='coerce')
    out = pd.DataFrame(dict(template_id=uid, latitude=lat,longitude=lon, species=string('botanical.name','species'),
        scan_date=dates, height_m=numeric('treeHeight(m)','treeHeight','height_m'),
        trunk_diameter_m=numeric('DBH(m)','DBH','dbh_m'), crown_diameter_m=numeric('crownDiameterMax(m)','crownDiameterMax','crown_diameter_m'),
        crown_area_m2=numeric('crownProjectionArea(m2)','crownProjectionArea','crown_area_m2'),
        crown_start_height_m=numeric('crownStartHeight(m)','crownStartHeight'), wood_volume_l=numeric('totalVolume(L)','totalVolume')))
    good=(out.template_id!='') & out.latitude.between(47.8,48.5) & out.longitude.between(11,12.1)
    out=out.loc[good].drop_duplicates('template_id').reset_index(drop=True)
    if out.empty: raise ValueError('No valid TreeML rows; check CSV headers and coordinates')
    x,y=TO_METRIC.transform(out.longitude.to_numpy(),out.latitude.to_numpy()); out['x']=x;out['y']=y
    print(f'TreeML: {len(df):,} rows, {len(out):,} valid unique IDs',flush=True)
    return out, len(df)


def read_boundary(path):
    g=gpd.read_file(path)
    if g.crs is None: raise ValueError('Boundary file must declare a CRS (GeoJSON normally EPSG:4326)')
    g=g.to_crs(METRIC)
    geom=shapely.union_all(shapely.make_valid(g.geometry.to_numpy()))
    if geom.is_empty or geom.geom_type not in ('Polygon','MultiPolygon'):
        raise ValueError('Boundary must contain polygon(s)')
    if not 250e6 < geom.area < 400e6:
        print(f'WARNING: boundary area {geom.area/1e6:.2f} km² differs from typical Munich city area; verify supplied boundary.',flush=True)
    print(f'Boundary: {len(g)} features, {geom.area/1e6:.2f} km²',flush=True)
    shapely.prepare(geom)
    return geom


def read_bavaria(paths, boundary):
    chunks=[]; counts=[]; footprints=[]
    for path in paths:
        for layer, gtype in pyogrio.list_layers(path):
            if not gtype or 'point' not in str(gtype).lower() or 'multi' in str(gtype).lower(): continue
            info=pyogrio.read_info(path,layer=layer,force_feature_count=True,force_total_bounds=True)
            crs=info['crs']
            if not crs: raise ValueError(f'Missing CRS in {path}:{layer}')
            tr=Transformer.from_crs(METRIC,crs,always_xy=True)
            bounds=tr.transform_bounds(*boundary.bounds,densify_pts=21)
            layer_bounds=info.get('total_bounds')
            total=int(info['features'])
            stat=dict(file=Path(path).name,layer=str(layer),source_rows=total,inside_munich=0)
            counts.append(stat)
            if layer_bounds is not None and np.all(np.isfinite(layer_bounds)):
                footprints.append(box(*Transformer.from_crs(crs,METRIC,always_xy=True).transform_bounds(*layer_bounds,densify_pts=21)))
                if not box(*layer_bounds).intersects(box(*bounds)): continue
            fields={norm(f):f for f in info['fields']}
            sid=fields.get('id')
            df=pyogrio.read_dataframe(path,layer=layer,bbox=bounds,columns=[sid] if sid else [],fid_as_index=True)
            if df.empty: continue
            if df.crs is None: raise ValueError(f'Missing CRS while reading {layer}')
            if CRS.from_user_input(df.crs) != CRS.from_user_input(METRIC): df=df.to_crs(METRIC)
            x=df.geometry.x.to_numpy(); y=df.geometry.y.to_numpy()
            mask=np.isfinite(x)&np.isfinite(y)&shapely.intersects_xy(boundary,x,y)
            if not np.any(mask): continue
            df=df.loc[mask]; x=x[mask];y=y[mask]
            # Layer and filename namespace prevent collisions between regional IDs.
            source_id=(df[sid].astype(str).to_numpy() if sid else df.index.astype(str).to_numpy())
            chunk=pd.DataFrame(dict(x=x,y=y,source_file=Path(path).name,source_layer=str(layer),source_id=source_id,source_fid=df.index.astype(str).to_numpy()))
            chunks.append(chunk);stat['inside_munich']=len(chunk)
            print(f'  {Path(path).name}:{layer}: {len(chunk):,} within city',flush=True)
    if not chunks: raise ValueError('No Bavarian point records inside the boundary; check GeoPackage region and CRS')
    b=pd.concat(chunks,ignore_index=True)
    coverage=float(shapely.intersection(shapely.union_all(footprints),boundary).area/boundary.area) if footprints else None
    if coverage is not None and coverage<0.99:
        print(f'WARNING: source layer bounding boxes cover only {coverage:.1%} of city area; obtain other regional files if needed. This is a coarse coverage check.',flush=True)
    print(f'Bavaria: {len(b):,} detections inside Munich before spacing selection.',flush=True)
    return b,counts,coverage


def random_spaced_locations(xy, target, distance, seed, trials=3,
                            cell_size=500.0, balance=0.75):
    """Weighted random greedy selection, with a hard metric exclusion radius.

    The grid controls sampling weights only; no point is snapped to it.
    Each candidate gets an exponential random priority with rate n_cell**(-balance).
    balance=0 gives uniform per-record sampling; 1 gives equal initial total
    sampling rate per occupied cell. The default is a compromise.
    """
    if not len(xy):
        raise ValueError('No candidate locations')
    kdt = cKDTree(xy)
    rng = np.random.default_rng(seed)
    best = np.empty(0, dtype=np.int64)
    counts = []
    for t in range(trials):
        # Randomize the grid origin to avoid depending on arbitrary cell edges.
        cells = np.floor((xy - xy.min(axis=0) + rng.uniform(0, cell_size, 2)) / cell_size).astype(np.int64)
        # Encode cell pairs as a compact integer, then count occupancy.
        key = cells[:, 0] * (int(cells[:, 1].max()) + 1) + cells[:, 1]
        _, inv, n = np.unique(key, return_inverse=True, return_counts=True)
        inv = inv.ravel()
        priority = rng.exponential(size=len(xy)) * n[inv].astype(float)**balance
        order = np.argsort(priority, kind='stable')
        blocked = np.zeros(len(xy), dtype=bool)
        selected = []
        for i in order:
            if blocked[i]:
                continue
            selected.append(int(i))
            blocked[kdt.query_ball_point(xy[i], distance)] = True
            if len(selected) == target:
                break
        ids = np.asarray(selected, dtype=np.int64)
        counts.append(len(ids))
        print(f'  Random trial {t+1}/{trials}: {len(ids):,}/{target:,} locations', flush=True)
        if len(ids) > len(best):
            best = ids
        if len(ids) == target:
            return ids, counts
    raise ValueError(f'Only {len(best):,} separated locations found for target {target:,}; '
                     'try more --trials or check coverage. No partial network exported.')


def validate(xy, radius):
    """Check planar nearest distances and WGS84 ellipsoidal distances independently."""
    if len(xy)<2: return dict(min_projected_m=None,min_geodesic_m=None,pairs_below_minimum=0)
    kdt=cKDTree(xy); dist, idx=kdt.query(xy,k=2)
    lon,lat=TO_GPS.transform(xy[:,0],xy[:,1]);
    # At Munich's UTM scale, a 2% search margin is deliberately conservative.
    # All possible violations and all pairs that could beat the planar minimum are checked.
    cutoff=max(radius,float(dist[:,1].min()))*1.02+1
    pairs=kdt.query_pairs(cutoff,output_type='ndarray')
    if len(pairs)==0: raise AssertionError('Nearest-pair validation failed')
    _,_,geo=GEOD.inv(lon[pairs[:,0]],lat[pairs[:,0]],lon[pairs[:,1]],lat[pairs[:,1]])
    min_geo=float(np.min(geo)); violations=int(np.sum(geo<radius-1e-7)); min_proj=float(dist[:,1].min())
    if violations or min_proj<radius-1e-7: raise AssertionError(f'Spacing validation failed: {violations} geodesic violations; min projected {min_proj:.6f}, geodesic {min_geo:.6f}')
    return dict(min_projected_m=min_proj,min_geodesic_m=min_geo,pairs_below_minimum=violations)


def num(v):
    try:
        f=float(v);return f if math.isfinite(f) else None
    except (ValueError,TypeError): return None


def text_or_none(v):
    return str(v) if v is not None and not pd.isna(v) and str(v).strip() and str(v).lower() not in ('unknown','unidentified','na','nan','none') else None


def stable_bavaria_id(row):
    key=f'{row.source_file}|{row.source_layer}|{row.source_fid}'
    return 'by_'+hashlib.sha256(key.encode()).hexdigest()[:24]


def eligible_profiles(tum):
    species=tum.species.astype(str).str.strip()
    normalized=species.map(norm)
    unknown=normalized.isin({'','na','nan','none','null','unidentified','unknown','notavailable','notidentified','unbekannt','unbestimmt','notspecified','notdetermined','undetermined','unidentifiedspecies','unknownspecies','unidentifiedtree','unknownsp','notidentifiedspecies','notspecifiedspecies','notapplicable','0'})
    unknown |= species.str.contains(r'unknown|unidentified|unbekannt|not identified|undetermined',case=False,regex=True)
    height=np.isfinite(tum.height_m)&(tum.height_m>0)
    width=np.isfinite(tum.crown_diameter_m)&(tum.crown_diameter_m>0)
    stats={'unknown_species':int(unknown.sum()),'missing_or_invalid_height':int((~height).sum()),'missing_or_invalid_crown_width':int((~width).sum())}
    return tum.loc[~unknown&height&width].reset_index(drop=True),stats


def select_donors(tum, limit, seed):
    donors = tum.sort_values('template_id').reset_index(drop=True)
    return donors.iloc[np.random.default_rng(seed).permutation(len(donors))[:limit]].reset_index(drop=True)


def keep_originals(donors,boundary,distance,seed,trials):
    """Multi-order greedy maximal independent set; prefer largest retained count."""
    xy=donors[['x','y']].to_numpy()
    inside=shapely.intersects_xy(boundary,xy[:,0],xy[:,1])
    kd=cKDTree(xy)
    neighbors=kd.query_ball_point(xy,distance)
    degree=np.array([sum(inside[j] for j in ns)-1 for ns in neighbors])
    rng=np.random.default_rng(seed)
    best=np.empty(0,dtype=int)
    for t in range(max(12,trials)):
        # Low-degree candidates tend to retain more originals; vary tie breaks
        # and try random orders too, retaining the largest maximal set.
        noise=rng.random(len(xy))
        priority=noise if t%3==2 else degree+noise*(1 if t%3==0 else 3)
        blocked=~inside.copy(); chosen=[]
        for i in np.argsort(priority,kind='stable'):
            if blocked[i]: continue
            chosen.append(int(i));blocked[neighbors[i]]=True
        if len(chosen)>len(best): best=np.array(chosen,dtype=int)
    # Every omitted in-city original must conflict with a retained original.
    if len(best):
        d,_=cKDTree(xy[best]).query(xy)
        if np.any(inside & (d>distance)):
            raise AssertionError('Original selection not maximal')
    return best,inside


def make_hybrid_records(donors,b,kept,inside,b_ids,seed):
    kept=set(map(int,kept)); moved=[i for i in range(len(donors)) if i not in kept]
    rng=np.random.default_rng(seed+1)
    assigned=dict(zip(moved,rng.permutation(b_ids)))
    records=[]
    for i,r in enumerate(donors.itertuples(index=False)):
        h=num(r.height_m)
        d=dict(id='tum_'+r.template_id,source='treeml',species=str(r.species),height_m=h,
            trunk_diameter_m=num(r.trunk_diameter_m),crown_diameter_m=num(r.crown_diameter_m),
            crown_area_m2=num(r.crown_area_m2),crown_start_height_m=num(r.crown_start_height_m),
            wood_volume_l=num(r.wood_volume_l),scan_date=text_or_none(r.scan_date),
            source_tree_id=r.template_id,template_tree_id=r.template_id,template_height_m=h,template_scale_y=1.0,
            original_latitude=float(r.latitude),original_longitude=float(r.longitude),access_verified=False,model_url=None)
        if i in kept:
            d.update(latitude=float(r.latitude),longitude=float(r.longitude),location_source='treeml',
                location_id='treeml_'+r.template_id,location_source_record_id=r.template_id,
                source_file=None,source_layer=None,source_fid=None,model_representation='original_treeml_profile',
                location_quality='original_scan_location',species_verified_at_assigned_location=True,relocation_reason=None)
        else:
            site=b.iloc[assigned[i]];lon,lat=TO_GPS.transform(site.x,site.y)
            d.update(latitude=float(lat),longitude=float(lon),location_source='bavaria',
                location_id=stable_bavaria_id(site),location_source_record_id=str(site.source_id),
                source_file=site.source_file,source_layer=site.source_layer,source_fid=site.source_fid,
                model_representation='relocated_treeml_profile',location_quality='aerial_detection_trunk_unverified',
                species_verified_at_assigned_location=False,relocation_reason='spacing_conflict' if inside[i] else 'outside_munich')
        records.append(d)
    for key in ('id','location_id'):
        if len({r[key] for r in records})!=len(records): raise AssertionError('Duplicate '+key)
    return records


def full_rows(path, records):
    """Preserve exact raw CSV cells, header order and original IDs.

    The supplied TreeML file already contains full unique treeID values.
    Use the same normalization as the selection parser for other editions.
    """
    by_id = {r['source_tree_id']: r for r in records}
    if len(by_id) != len(records):
        raise ValueError('Duplicate selected TreeML IDs')
    # Detect delimiter and encoding using header, not arbitrary numeric samples.
    for enc in ('utf-8-sig', 'cp1252'):
        try:
            with path.open(encoding=enc, newline='') as src:
                raw = src.readline()
                candidates = [(d, next(csv.reader([raw], delimiter=d))) for d in (',',';','\t')]
                sep, header = max(candidates, key=lambda p: len(p[1]))
                lookup = {norm(h): i for i,h in enumerate(header)}
                def col(*names, required=True):
                    for n in names:
                        if norm(n) in lookup: return lookup[norm(n)]
                    if required: raise ValueError(f'Missing original CSV column: {names}')
                    return None
                iid=col('treeID','tree_id','id'); ilat=col('location.lat','location.latitude','latitude','lat'); ilon=col('location.long','location.longitude','location.lon','longitude','lon','lng')
                ip=col('projectID','project_id','project',required=False); idate=col('date','scan_date',required=False)
                if len(set(header)) != len(header): raise ValueError('Duplicate CSV headers')
                out=[]; provenance=[]; seen=set()
                for line,row in enumerate(csv.reader(src,delimiter=sep),2):
                    if not row: continue
                    if len(row)!=len(header): raise ValueError(f'CSV line {line}: wrong field count')
                    t=row[iid].strip(); d=row[idate].strip() if idate is not None else ''; p=row[ip].strip() if ip is not None else ''
                    if re.match(r'^\d{4}-\d{2}-\d{2}_',t): uid=t
                    elif re.match(r'^\d{4}-\d{2}-\d{2}_',p): uid=p+'_'+(t.zfill(6) if t.isdigit() else t)
                    elif d and p: uid=f'{d}_{p}_{t.zfill(6) if t.isdigit() else t}'
                    else: uid=t
                    if uid not in by_id: continue
                    if uid in seen: raise ValueError(f'Duplicate source row for {uid}')
                    r=by_id[uid]; seen.add(uid)
                    oldlat=float(row[ilat].replace(',','.')); oldlon=float(row[ilon].replace(',','.'))
                    if not math.isclose(oldlat,r['original_latitude'],abs_tol=1e-9,rel_tol=0) or not math.isclose(oldlon,r['original_longitude'],abs_tol=1e-9,rel_tol=0):
                        raise ValueError(f'Original coordinate mismatch: {uid}')
                    for key,i in [('latitude',ilat),('longitude',ilon)]:
                        if float(row[i].replace(',','.')) != r[key]: row[i]=repr(r[key])
                    out.append(row); provenance.append(r)
                if seen!=set(by_id): raise ValueError(f'Selected IDs missing in source CSV: {sorted(set(by_id)-seen)[:5]}')
                return header,out,provenance
        except UnicodeDecodeError:
            if enc=='cp1252': raise
    raise ValueError('Unable to read CSV')


def write_spreadsheets(source, records, summary, output, csv_only=False):
    """Write original-schema CSV and optional native Excel, without a DB."""
    header, rows, provenance=full_rows(source,records)
    csv_path=output.with_suffix('.csv'); xlsx_path=output.with_suffix('.xlsx')
    targets=[csv_path] if csv_only else [csv_path,xlsx_path]
    if source.resolve() in [p.resolve() for p in targets]: raise ValueError('Output would overwrite source CSV')
    output.parent.mkdir(parents=True,exist_ok=True)
    tmp=[]
    try:
        with tempfile.NamedTemporaryFile(dir=output.parent,suffix='.csv',delete=False,mode='w',encoding='utf-8',newline='') as f:
            tmp.append(Path(f.name)); w=csv.writer(f); w.writerow(header); w.writerows(rows)
        if not csv_only:
            # Dependency is needed only for a native workbook, not CSV-only mode.
            import xlsxwriter
            with tempfile.NamedTemporaryFile(dir=output.parent,suffix='.xlsx',delete=False) as f: tmp.append(Path(f.name))
            with xlsxwriter.Workbook(str(tmp[1]),{'constant_memory':True,'strings_to_formulas':False,'strings_to_urls':False}) as book:
                head=book.add_format({'bold':True,'bg_color':'#244D39','font_color':'#FFFFFF','text_wrap':True,'valign':'vcenter'})
                gps=book.add_format({'num_format':'0.0000000000'})
                numfmt=book.add_format({'num_format':'0.##########'})
                ws=book.add_worksheet('TreeML'); ws.freeze_panes(1,1); ws.set_row(0,32)
                ws.set_column(0,len(header)-1,19)
                textfields={norm(s) for s in ('treeID','tree_id','id','projectID','project','project_id','botanical_name','botanical.name','species','date','scan_date')}
                gpsfields={norm(s) for s in ('location.latitude','location.lat','latitude','lat','location.longitude','location.long','longitude','lon','lng','location.lon')}
                for i,h in enumerate(header):
                    ws.write_string(0,i,h,head)
                    if norm(h) in textfields: ws.set_column(i,i,34)
                    if norm(h) in gpsfields: ws.set_column(i,i,20,gps)
                for rno,row in enumerate(rows,1):
                    for c,value in enumerate(row):
                        if value=='': continue
                        key=norm(header[c])
                        if key not in textfields:
                            try: n=float(value)
                            except ValueError: n=None
                            if n is not None and math.isfinite(n):
                                ws.write_number(rno,c,n,gps if key in gpsfields else numfmt); continue
                        ws.write_string(rno,c,value)
                ws.autofilter(0,0,len(rows),len(header)-1)
                # Keep the main sheet's 1,169 columns identical; provenance is separate.
                ps=book.add_worksheet('Location provenance')
                fields=['source_tree_id','id','location_id','location_source','original_latitude','original_longitude','latitude','longitude','species_verified_at_assigned_location','source_file','source_layer','source_fid','relocation_reason','access_verified']
                ps.freeze_panes(1,1);ps.set_row(0,32);ps.set_column(0,len(fields)-1,24);ps.set_column(0,2,37)
                for i,k in enumerate(fields): ps.write_string(0,i,k,head)
                for i,r in enumerate(provenance,1):
                    for j,k in enumerate(fields):
                        v=r.get(k)
                        if v is None: continue
                        ps.write(i,j,v,gps if k in ('latitude','longitude','original_latitude','original_longitude') else None)
                ps.autofilter(0,0,len(provenance),len(fields)-1)
                ss=book.add_worksheet('Summary');ss.set_column(0,0,45);ss.set_column(1,1,85);ss.write_row(0,0,['Metric','Value'],head)
                info=[('Selected trees',len(rows)),('Original columns',len(header)),('Original locations retained',summary['original_locations_kept']),('Relocated to Bavaria',summary['relocated_to_bavaria']),('Minimum requested distance (m)',summary['minimum_requested_m']),('Minimum geodesic distance (m)',summary['final_validation']['min_geodesic_m']),('Pairs below minimum',summary['final_validation']['pairs_below_minimum']),('Bavarian detections in Munich',summary['bavaria_inside_munich']),('Seed',summary['seed']),('Distinct species labels',len({r['species'] for r in records})),('TreeML source',TREEML_DOI),('Bavarian source',PORTAL),('Interpretation','Relocated profiles describe the original scanned tree, not the physical host.'),('Coordinates','Local scan XYZ and altitude remain original. Use latitude and longitude for assigned positions.'),('Access','Bavarian detections and pedestrian access are not field-verified.')]
                wrap=book.add_format({'text_wrap':True,'valign':'top'})
                for i,(k,v) in enumerate(info,1):
                    ss.write_string(i,0,k);ss.write(i,1,v,wrap if isinstance(v,str) else None)
                    if isinstance(v,str) and len(v)>70:ss.set_row(i,35)
        # Round-trip validation of the exact CSV cell values before publishing.
        with tmp[0].open(encoding='utf-8',newline='') as f:
            rd=csv.reader(f)
            if next(rd)!=header: raise ValueError('CSV header validation failed')
            for expected in rows:
                if next(rd,None)!=expected: raise ValueError('CSV value validation failed')
            if next(rd,None) is not None: raise ValueError('CSV row count validation failed')
        for t,dest in zip(tmp,targets): t.replace(dest)
    finally:
        for t in tmp:t.unlink(missing_ok=True)
    print(f'Exported {len(rows):,} rows × {len(header):,} original columns.')
    for dest in targets: print(f'Created: {dest.resolve()}')


def main():
    data=Path(__file__).resolve().parent.parent/'data'
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--csv','--original',dest='csv',type=Path,default=data/'231025_TreeML_Dataset.csv')
    p.add_argument('--gpkg',type=Path,nargs='+',help='Local Bavarian GeoPackage(s), otherwise cached/downloaded')
    p.add_argument('--boundary',type=Path,help='Local Munich city/district GeoJSON, otherwise cached/downloaded')
    p.add_argument('--cache',type=Path,default=data/'tree_network_data')
    p.add_argument('--distance',type=float,default=100)
    p.add_argument('--limit',type=int,default=1500)
    p.add_argument('--seed',type=int,default=42)
    p.add_argument('--trials',type=int,default=3)
    p.add_argument('--balance',type=float,default=.75)
    p.add_argument('--cell-size',type=float,default=500)
    p.add_argument('--output',type=Path,help='Output basename or CSV/XLSX path; defaults to backend/data/TreeML_1500_100m')
    p.add_argument('--csv-only',action='store_true',help='Skip native Excel workbook; CSV is still Excel-compatible')
    a=p.parse_args()
    if not np.isfinite([a.distance,a.balance,a.cell_size]).all() or a.distance<=0 or a.trials<1 or a.limit<1 or a.seed<0 or not 0<=a.balance<=1 or a.cell_size<=0: p.error('Invalid selection settings')
    if not a.csv.is_file(): p.error(f'Original TreeML CSV not found: {a.csv}. Put it in backend/data or pass --csv /path/to/file.csv')
    if not a.csv_only:
        try: import xlsxwriter
        except ImportError: p.error('Install xlsxwriter or use --csv-only')
    output=a.output or data/f'TreeML_{a.limit}_{a.distance:g}m'
    if output.suffix.lower() in ('.csv','.xlsx'): output=output.with_suffix('')
    tum,total=read_treeml(a.csv)
    tum,excluded=eligible_profiles(tum)
    print(f'Eligible profiles: {len(tum):,}; exclusions (may overlap): {excluded}',flush=True)
    if a.limit>len(tum): raise ValueError(f'Only {len(tum)} eligible profiles for {a.limit} requested trees')
    paths=a.gpkg or [download(BAVARIA_URL,a.cache/'124028_baeume.gpkg',b'SQLite format 3\x00')]
    if len({f.resolve() for f in paths})!=len(paths) or len({f.name for f in paths})!=len(paths): p.error('GeoPackages must be distinct')
    boundary=read_boundary(a.boundary or download(BOUNDARY_URL,a.cache/'munich_districts.geojson'))
    b,layer_counts,coverage=read_bavaria(paths,boundary)
    donors=select_donors(tum,a.limit,a.seed)
    separation=a.distance*1.002+.01
    kept,inside=keep_originals(donors,boundary,separation,a.seed,a.trials)
    remaining=a.limit-len(kept)
    print(f'Original positions retained: {len(kept):,}; relocation required: {remaining:,}',flush=True)
    bx=b[['x','y']].to_numpy();allowed=np.arange(len(b))
    if len(kept):
        nearest,_=cKDTree(donors.iloc[kept][['x','y']].to_numpy()).query(bx)
        allowed=allowed[nearest>separation]
    if remaining:
        local_ids,_=random_spaced_locations(bx[allowed],remaining,separation,a.seed,a.trials,a.cell_size,a.balance)
        b_ids=allowed[local_ids]
    else: b_ids=np.empty(0,dtype=int)
    records=make_hybrid_records(donors,b,kept,inside,b_ids,a.seed)
    if len(records)!=a.limit or not all(r['species'] and r['height_m']>0 and r['crown_diameter_m']>0 for r in records):raise ValueError('Invalid selected profiles')
    xx,yy=TO_METRIC.transform([r['longitude'] for r in records],[r['latitude'] for r in records]); exported=np.column_stack((xx,yy))
    if not np.all(shapely.intersects_xy(boundary.buffer(.01),exported[:,0],exported[:,1])):raise ValueError('Exported point outside Munich')
    final=validate(exported,a.distance)
    summary=dict(original_locations_kept=len(kept),relocated_to_bavaria=remaining,minimum_requested_m=a.distance,final_validation=final,bavaria_inside_munich=len(b),seed=a.seed)
    print('Distance validation:',final,flush=True)
    write_spreadsheets(a.csv,records,summary,output,a.csv_only)
    print('New selection generated directly from original datasets; no previous selection was required.')

if __name__=='__main__':
    try: main()
    except (OSError,ValueError,RuntimeError,AssertionError,requests.RequestException,csv.Error) as e:
        print(f'Error: {e}',file=sys.stderr);sys.exit(1)
