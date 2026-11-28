import 'dart:math' as math;

/// Geo helpers and the tree selection algorithm (mock version).
///
/// The real pipeline runs on the city's tree register / OpenStreetMap; here we
/// reproduce its result: a hex grid with 320 m spacing over Munich (so every
/// Ratsch-Baum is ≥300 m from the next) where cells without a suitable tree
/// are dropped (~30%).

const earthRadiusM = 6371000.0;

class LatLon {
  const LatLon(this.lat, this.lon);
  final double lat;
  final double lon;
}

double haversineM(double lat1, double lon1, double lat2, double lon2) {
  final p1 = lat1 * math.pi / 180;
  final p2 = lat2 * math.pi / 180;
  final dp = p2 - p1;
  final dl = (lon2 - lon1) * math.pi / 180;
  final a =
      math.pow(math.sin(dp / 2), 2) +
      math.cos(p1) * math.cos(p2) * math.pow(math.sin(dl / 2), 2);
  return 2 * earthRadiusM * math.asin(math.sqrt(a));
}

/// Moves a point by metres east/north.
LatLon offsetM(double lat, double lon, double eastM, double northM) {
  final dLat = northM / 111200.0;
  final dLon = eastM / (111320.0 * math.cos(lat * math.pi / 180));
  return LatLon(lat + dLat, lon + dLon);
}

/// Bounding box used by the map projection.
const munichSouth = 48.055;
const munichNorth = 48.252;
const munichWest = 11.355;
const munichEast = 11.728;

/// Rough outline of the city of Munich (clockwise).
const munichOutline = <LatLon>[
  LatLon(48.2480, 11.5000),
  LatLon(48.2480, 11.5600),
  LatLon(48.2400, 11.6100),
  LatLon(48.2150, 11.6350),
  LatLon(48.1950, 11.6600),
  LatLon(48.1800, 11.7000),
  LatLon(48.1550, 11.7200),
  LatLon(48.1300, 11.7230),
  LatLon(48.1050, 11.7000),
  LatLon(48.0850, 11.6800),
  LatLon(48.0650, 11.6400),
  LatLon(48.0620, 11.6000),
  LatLon(48.0620, 11.5500),
  LatLon(48.0700, 11.5100),
  LatLon(48.0950, 11.4700),
  LatLon(48.1100, 11.4300),
  LatLon(48.1300, 11.3800),
  LatLon(48.1600, 11.3650),
  LatLon(48.1850, 11.3900),
  LatLon(48.2100, 11.4400),
  LatLon(48.2350, 11.4700),
];

/// The Isar, north to south.
const isar = <LatLon>[
  LatLon(48.2520, 11.6420),
  LatLon(48.2200, 11.6300),
  LatLon(48.1900, 11.6150),
  LatLon(48.1650, 11.6020),
  LatLon(48.1450, 11.5920),
  LatLon(48.1300, 11.5850),
  LatLon(48.1150, 11.5700),
  LatLon(48.0950, 11.5580),
  LatLon(48.0750, 11.5450),
  LatLon(48.0550, 11.5300),
];

/// Englischer Garten (rough).
const englischerGarten = <LatLon>[
  LatLon(48.1450, 11.5850),
  LatLon(48.1550, 11.5880),
  LatLon(48.1700, 11.5950),
  LatLon(48.1850, 11.6050),
  LatLon(48.1830, 11.6130),
  LatLon(48.1650, 11.6050),
  LatLon(48.1500, 11.5960),
  LatLon(48.1430, 11.5900),
];

class District {
  const District(this.name, this.lat, this.lon);
  final String name;
  final double lat;
  final double lon;
}

/// Munich's 25 city districts (approximate centres).
const districts = <District>[
  District('Altstadt-Lehel', 48.137, 11.580),
  District('Ludwigsvorstadt-Isarvorstadt', 48.130, 11.560),
  District('Maxvorstadt', 48.150, 11.565),
  District('Schwabing-West', 48.165, 11.570),
  District('Au-Haidhausen', 48.128, 11.595),
  District('Sendling', 48.118, 11.545),
  District('Sendling-Westpark', 48.118, 11.515),
  District('Schwanthalerhöhe', 48.135, 11.535),
  District('Neuhausen-Nymphenburg', 48.155, 11.525),
  District('Moosach', 48.180, 11.510),
  District('Milbertshofen-Am Hart', 48.190, 11.570),
  District('Schwabing-Freimann', 48.180, 11.605),
  District('Bogenhausen', 48.155, 11.630),
  District('Berg am Laim', 48.125, 11.635),
  District('Trudering-Riem', 48.125, 11.680),
  District('Ramersdorf-Perlach', 48.100, 11.640),
  District('Obergiesing-Fasangarten', 48.105, 11.595),
  District('Untergiesing-Harlaching', 48.095, 11.575),
  District('Thalkirchen-Obersendling', 48.085, 11.530),
  District('Hadern', 48.115, 11.480),
  District('Pasing-Obermenzing', 48.150, 11.460),
  District('Aubing-Lochhausen-Langwied', 48.155, 11.410),
  District('Allach-Untermenzing', 48.190, 11.465),
  District('Feldmoching-Hasenbergl', 48.215, 11.535),
  District('Laim', 48.135, 11.505),
];

String nearestDistrict(double lat, double lon) {
  var best = districts.first;
  var bestD = double.infinity;
  for (final d in districts) {
    final dy = d.lat - lat;
    final dx = (d.lon - lon) * 0.667; // cos(48°)
    final dist = dx * dx + dy * dy;
    if (dist < bestD) {
      bestD = dist;
      best = d;
    }
  }
  return best.name;
}

bool insidePolygon(double lat, double lon, List<LatLon> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i];
    final b = poly[j];
    if ((a.lat > lat) != (b.lat > lat) &&
        lon < (b.lon - a.lon) * (lat - a.lat) / (b.lat - a.lat) + a.lon) {
      inside = !inside;
    }
  }
  return inside;
}

/// Funnel numbers shown in the "How we picked them" showcase.
class SelectionStep {
  const SelectionStep(this.label, this.detail, this.count);
  final String label;
  final String detail;
  final int count;
}

/// Places one candidate per hex cell (320 m spacing → ≥300 m apart after a
/// small jitter) inside the city outline. Returns the selected positions.
List<LatLon> selectRatschTrees({int seed = 2026}) {
  final rnd = math.Random(seed);
  const spacingM = 320.0;
  const jitterM = 9.0;
  final rowStep = spacingM * math.sqrt(3) / 2;
  const lat0 = munichSouth;
  const lon0 = munichWest;
  final widthM = haversineM(lat0, munichWest, lat0, munichEast);
  final heightM = haversineM(munichSouth, lon0, munichNorth, lon0);

  final result = <LatLon>[];
  var row = 0;
  for (var y = 0.0; y <= heightM; y += rowStep, row++) {
    final shift = row.isOdd ? spacingM / 2 : 0.0;
    for (var x = shift; x <= widthM; x += spacingM) {
      final jx = (rnd.nextDouble() * 2 - 1) * jitterM;
      final jy = (rnd.nextDouble() * 2 - 1) * jitterM;
      final p = offsetM(lat0, lon0, x + jx, y + jy);
      if (!insidePolygon(p.lat, p.lon, munichOutline)) continue;
      // No suitable public, spacious, healthy tree in ~30% of cells
      // (forest, rail yards, private ground, narrow pavements only).
      final noSuitableTree = rnd.nextDouble() < 0.30;
      if (noSuitableTree) continue;
      result.add(p);
    }
  }
  return result;
}
