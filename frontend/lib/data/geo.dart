import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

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

/// Greater Munich area covered by the bundled street map (Freising/Dachau …
/// Starnberg, Fürstenfeldbruck … Ebersberg/Erding).
const regionSouth = 47.95;
const regionNorth = 48.42;
const regionWest = 11.15;
const regionEast = 12.00;

/// City limits of Munich (OpenStreetMap relation 62428, simplified).
const munichOutline = <LatLon>[
  LatLon(48.15807, 11.36078),
  LatLon(48.15842, 11.37120),
  LatLon(48.15797, 11.37025),
  LatLon(48.15683, 11.36982),
  LatLon(48.15598, 11.37491),
  LatLon(48.15549, 11.37516),
  LatLon(48.15554, 11.37386),
  LatLon(48.15409, 11.37442),
  LatLon(48.15419, 11.37358),
  LatLon(48.15355, 11.37391),
  LatLon(48.15322, 11.37802),
  LatLon(48.15384, 11.37804),
  LatLon(48.15383, 11.37952),
  LatLon(48.15308, 11.38289),
  LatLon(48.14967, 11.38318),
  LatLon(48.14977, 11.38402),
  LatLon(48.14902, 11.38402),
  LatLon(48.14965, 11.38553),
  LatLon(48.14733, 11.38724),
  LatLon(48.14793, 11.38914),
  LatLon(48.14598, 11.39026),
  LatLon(48.14575, 11.38941),
  LatLon(48.14189, 11.39127),
  LatLon(48.14122, 11.38953),
  LatLon(48.13666, 11.39218),
  LatLon(48.13598, 11.38998),
  LatLon(48.13544, 11.39017),
  LatLon(48.13458, 11.38819),
  LatLon(48.13168, 11.38941),
  LatLon(48.12974, 11.38872),
  LatLon(48.12787, 11.38962),
  LatLon(48.12853, 11.39301),
  LatLon(48.12551, 11.39442),
  LatLon(48.12517, 11.40227),
  LatLon(48.12620, 11.40896),
  LatLon(48.12749, 11.41288),
  LatLon(48.13250, 11.42265),
  LatLon(48.13654, 11.42626),
  LatLon(48.13756, 11.42998),
  LatLon(48.13689, 11.43462),
  LatLon(48.13611, 11.43604),
  LatLon(48.13666, 11.43637),
  LatLon(48.13537, 11.43857),
  LatLon(48.13461, 11.43813),
  LatLon(48.13359, 11.44747),
  LatLon(48.13308, 11.44704),
  LatLon(48.13115, 11.44812),
  LatLon(48.13292, 11.44978),
  LatLon(48.13249, 11.45115),
  LatLon(48.13328, 11.45137),
  LatLon(48.13314, 11.45337),
  LatLon(48.13204, 11.46014),
  LatLon(48.13090, 11.45947),
  LatLon(48.12993, 11.46369),
  LatLon(48.12823, 11.46497),
  LatLon(48.12309, 11.46477),
  LatLon(48.11851, 11.46567),
  LatLon(48.11471, 11.46506),
  LatLon(48.11450, 11.46340),
  LatLon(48.10865, 11.46360),
  LatLon(48.10525, 11.46297),
  LatLon(48.10521, 11.46963),
  LatLon(48.10583, 11.46969),
  LatLon(48.10461, 11.47485),
  LatLon(48.09938, 11.47085),
  LatLon(48.09538, 11.47411),
  LatLon(48.09011, 11.47207),
  LatLon(48.08877, 11.47634),
  LatLon(48.08699, 11.47473),
  LatLon(48.08667, 11.47363),
  LatLon(48.08319, 11.47092),
  LatLon(48.08219, 11.47326),
  LatLon(48.08181, 11.47194),
  LatLon(48.08122, 11.47292),
  LatLon(48.08215, 11.47337),
  LatLon(48.07635, 11.48703),
  LatLon(48.07422, 11.48580),
  LatLon(48.07377, 11.48713),
  LatLon(48.07496, 11.48800),
  LatLon(48.07538, 11.48665),
  LatLon(48.07626, 11.48724),
  LatLon(48.06929, 11.50356),
  LatLon(48.06694, 11.50258),
  LatLon(48.06547, 11.50367),
  LatLon(48.06239, 11.50421),
  LatLon(48.06162, 11.50876),
  LatLon(48.06440, 11.51150),
  LatLon(48.06336, 11.51560),
  LatLon(48.06637, 11.51701),
  LatLon(48.06733, 11.51882),
  LatLon(48.06735, 11.52212),
  LatLon(48.06654, 11.52210),
  LatLon(48.06646, 11.52296),
  LatLon(48.06837, 11.52389),
  LatLon(48.06898, 11.52825),
  LatLon(48.07194, 11.52905),
  LatLon(48.07616, 11.53153),
  LatLon(48.07768, 11.53348),
  LatLon(48.07786, 11.54237),
  LatLon(48.07459, 11.54176),
  LatLon(48.07353, 11.54360),
  LatLon(48.07305, 11.54313),
  LatLon(48.07195, 11.54397),
  LatLon(48.06831, 11.54407),
  LatLon(48.06813, 11.54542),
  LatLon(48.07461, 11.54903),
  LatLon(48.07466, 11.54991),
  LatLon(48.07487, 11.54916),
  LatLon(48.08502, 11.55397),
  LatLon(48.08360, 11.56249),
  LatLon(48.08518, 11.56291),
  LatLon(48.08890, 11.57323),
  LatLon(48.08882, 11.57438),
  LatLon(48.08934, 11.57443),
  LatLon(48.09388, 11.58692),
  LatLon(48.09343, 11.58856),
  LatLon(48.08507, 11.59262),
  LatLon(48.08526, 11.59451),
  LatLon(48.08582, 11.59472),
  LatLon(48.08587, 11.59770),
  LatLon(48.08659, 11.59836),
  LatLon(48.08735, 11.60177),
  LatLon(48.08506, 11.60353),
  LatLon(48.08681, 11.60650),
  LatLon(48.08704, 11.61198),
  LatLon(48.08811, 11.61169),
  LatLon(48.08802, 11.61518),
  LatLon(48.08863, 11.61675),
  LatLon(48.08811, 11.62375),
  LatLon(48.08733, 11.62371),
  LatLon(48.08597, 11.63304),
  LatLon(48.08428, 11.63304),
  LatLon(48.07821, 11.66557),
  LatLon(48.07805, 11.67175),
  LatLon(48.07821, 11.67345),
  LatLon(48.07878, 11.67371),
  LatLon(48.07749, 11.68565),
  LatLon(48.07916, 11.68407),
  LatLon(48.08149, 11.68352),
  LatLon(48.08380, 11.68096),
  LatLon(48.09180, 11.68277),
  LatLon(48.09248, 11.68450),
  LatLon(48.09221, 11.68873),
  LatLon(48.09354, 11.68711),
  LatLon(48.09401, 11.68906),
  LatLon(48.09493, 11.68888),
  LatLon(48.10257, 11.70934),
  LatLon(48.10487, 11.71270),
  LatLon(48.11085, 11.71459),
  LatLon(48.11424, 11.70892),
  LatLon(48.11556, 11.71067),
  LatLon(48.11935, 11.69404),
  LatLon(48.12034, 11.69512),
  LatLon(48.11986, 11.69606),
  LatLon(48.12118, 11.69757),
  LatLon(48.12310, 11.69419),
  LatLon(48.12535, 11.69774),
  LatLon(48.12144, 11.70427),
  LatLon(48.12236, 11.70606),
  LatLon(48.12263, 11.70885),
  LatLon(48.12403, 11.71074),
  LatLon(48.12298, 11.71199),
  LatLon(48.12426, 11.71394),
  LatLon(48.12817, 11.71617),
  LatLon(48.12961, 11.71452),
  LatLon(48.12911, 11.71340),
  LatLon(48.13007, 11.71171),
  LatLon(48.13137, 11.71437),
  LatLon(48.13338, 11.71227),
  LatLon(48.13403, 11.71446),
  LatLon(48.13280, 11.71527),
  LatLon(48.13434, 11.72044),
  LatLon(48.13554, 11.71968),
  LatLon(48.13712, 11.72291),
  LatLon(48.13907, 11.72046),
  LatLon(48.13771, 11.71800),
  LatLon(48.13868, 11.71418),
  LatLon(48.14185, 11.71013),
  LatLon(48.14319, 11.71278),
  LatLon(48.14461, 11.71095),
  LatLon(48.14552, 11.71346),
  LatLon(48.14818, 11.71012),
  LatLon(48.14429, 11.67816),
  LatLon(48.15325, 11.67980),
  LatLon(48.15647, 11.67393),
  LatLon(48.16749, 11.68566),
  LatLon(48.16971, 11.68674),
  LatLon(48.17176, 11.68579),
  LatLon(48.17057, 11.69326),
  LatLon(48.17429, 11.69610),
  LatLon(48.17816, 11.69070),
  LatLon(48.17998, 11.69555),
  LatLon(48.18253, 11.69198),
  LatLon(48.18279, 11.68897),
  LatLon(48.18182, 11.68900),
  LatLon(48.18037, 11.68683),
  LatLon(48.18289, 11.66220),
  LatLon(48.18169, 11.66101),
  LatLon(48.17970, 11.66105),
  LatLon(48.17702, 11.66551),
  LatLon(48.17618, 11.66553),
  LatLon(48.17500, 11.65094),
  LatLon(48.17455, 11.65099),
  LatLon(48.17452, 11.64826),
  LatLon(48.17369, 11.64585),
  LatLon(48.17394, 11.64134),
  LatLon(48.17340, 11.64101),
  LatLon(48.17427, 11.63759),
  LatLon(48.17492, 11.63589),
  LatLon(48.17644, 11.63721),
  LatLon(48.17788, 11.63140),
  LatLon(48.17711, 11.63043),
  LatLon(48.17730, 11.62771),
  LatLon(48.18072, 11.62904),
  LatLon(48.18306, 11.63153),
  LatLon(48.18433, 11.62926),
  LatLon(48.18901, 11.63273),
  LatLon(48.19787, 11.63780),
  LatLon(48.20377, 11.63912),
  LatLon(48.20608, 11.64129),
  LatLon(48.20976, 11.64806),
  LatLon(48.21338, 11.65049),
  LatLon(48.21701, 11.65051),
  LatLon(48.21988, 11.64281),
  LatLon(48.22023, 11.64244),
  LatLon(48.22064, 11.64302),
  LatLon(48.22175, 11.63915),
  LatLon(48.22415, 11.63826),
  LatLon(48.22564, 11.63946),
  LatLon(48.22596, 11.63899),
  LatLon(48.22924, 11.62461),
  LatLon(48.22870, 11.62411),
  LatLon(48.22874, 11.62236),
  LatLon(48.22756, 11.62249),
  LatLon(48.22793, 11.61417),
  LatLon(48.22558, 11.61295),
  LatLon(48.22555, 11.60939),
  LatLon(48.22566, 11.60814),
  LatLon(48.22730, 11.60754),
  LatLon(48.22761, 11.60908),
  LatLon(48.22842, 11.60888),
  LatLon(48.22816, 11.60708),
  LatLon(48.22733, 11.60750),
  LatLon(48.22677, 11.60572),
  LatLon(48.21914, 11.61158),
  LatLon(48.21919, 11.60619),
  LatLon(48.21840, 11.60627),
  LatLon(48.21833, 11.60481),
  LatLon(48.21748, 11.60500),
  LatLon(48.21686, 11.60183),
  LatLon(48.21335, 11.60183),
  LatLon(48.21348, 11.58747),
  LatLon(48.22400, 11.58716),
  LatLon(48.22856, 11.58230),
  LatLon(48.22704, 11.56058),
  LatLon(48.22711, 11.54683),
  LatLon(48.22789, 11.54502),
  LatLon(48.22928, 11.54427),
  LatLon(48.22884, 11.54168),
  LatLon(48.23049, 11.53395),
  LatLon(48.23142, 11.53401),
  LatLon(48.23134, 11.53112),
  LatLon(48.23285, 11.52961),
  LatLon(48.24132, 11.52539),
  LatLon(48.24573, 11.51327),
  LatLon(48.24812, 11.50120),
  LatLon(48.24542, 11.49069),
  LatLon(48.24345, 11.49060),
  LatLon(48.24186, 11.49157),
  LatLon(48.24087, 11.49088),
  LatLon(48.23973, 11.49192),
  LatLon(48.23820, 11.49150),
  LatLon(48.23797, 11.48954),
  LatLon(48.23483, 11.49004),
  LatLon(48.23208, 11.48775),
  LatLon(48.22934, 11.48856),
  LatLon(48.22626, 11.48807),
  LatLon(48.22347, 11.48889),
  LatLon(48.22310, 11.49108),
  LatLon(48.21955, 11.47706),
  LatLon(48.21937, 11.47303),
  LatLon(48.21850, 11.47026),
  LatLon(48.21446, 11.46179),
  LatLon(48.21320, 11.46041),
  LatLon(48.21202, 11.46050),
  LatLon(48.21158, 11.45906),
  LatLon(48.20880, 11.45760),
  LatLon(48.20694, 11.44407),
  LatLon(48.20637, 11.44351),
  LatLon(48.20576, 11.43237),
  LatLon(48.20524, 11.43242),
  LatLon(48.20351, 11.41945),
  LatLon(48.20277, 11.41883),
  LatLon(48.20315, 11.41687),
  LatLon(48.20095, 11.40154),
  LatLon(48.20046, 11.39083),
  LatLon(48.19084, 11.38854),
  LatLon(48.19058, 11.39070),
  LatLon(48.18956, 11.39228),
  LatLon(48.18678, 11.39201),
  LatLon(48.18555, 11.39127),
  LatLon(48.18446, 11.39326),
  LatLon(48.18139, 11.39087),
  LatLon(48.17757, 11.38530),
  LatLon(48.17802, 11.38315),
  LatLon(48.17934, 11.38108),
  LatLon(48.17828, 11.37110),
  LatLon(48.17641, 11.36905),
  LatLon(48.17433, 11.36967),
  LatLon(48.16847, 11.36784),
  LatLon(48.16435, 11.36542),
  LatLon(48.16305, 11.36277),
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

/// Web-Mercator helpers in normalised units: the whole world is the unit
/// square, u = 0…1 west→east, v = 0…1 north→south (same as slippy-map tiles).
class Mercator {
  static double u(double lon) => (lon + 180) / 360;

  static double v(double lat) {
    final phi = lat * math.pi / 180;
    return (1 - math.log(math.tan(phi) + 1 / math.cos(phi)) / math.pi) / 2;
  }

  static double lon(double u) => u * 360 - 180;

  static double lat(double v) {
    final n = math.pi * (1 - 2 * v);
    return math.atan((math.exp(n) - math.exp(-n)) / 2) * 180 / math.pi;
  }
}

/// Web-Mercator projection scaled to metres at Munich's centre, so it lines
/// up with the bundled street map. World coordinates: x = east, y = south.
class WorldProjection {
  static const lat0 = 48.137;
  static const lon0 = 11.575;

  /// Metres per normalised Mercator unit at [lat0] (Earth's circumference
  /// along that parallel).
  static final double circumference =
      360 * 111320.0 * math.cos(lat0 * math.pi / 180);
  static final double _u0 = Mercator.u(lon0);
  static final double _v0 = Mercator.v(lat0);

  static Offset toMeters(double lat, double lon) => Offset(
    (Mercator.u(lon) - _u0) * circumference,
    (Mercator.v(lat) - _v0) * circumference,
  );

  static LatLon toLatLon(Offset m) => LatLon(
    Mercator.lat(_v0 + m.dy / circumference),
    Mercator.lon(_u0 + m.dx / circumference),
  );

  /// World metres → normalised Mercator (u, v).
  static Offset toMercator(Offset m) =>
      Offset(_u0 + m.dx / circumference, _v0 + m.dy / circumference);

  /// Normalised Mercator (u, v) → world metres.
  static Offset fromMercator(Offset uv) =>
      Offset((uv.dx - _u0) * circumference, (uv.dy - _v0) * circumference);

  /// The city of Munich.
  static final Rect munichBounds = Rect.fromPoints(
    toMeters(munichNorth, munichWest),
    toMeters(munichSouth, munichEast),
  );

  /// The area you can walk around in (greater Munich).
  static final Rect regionBounds = Rect.fromPoints(
    toMeters(regionNorth, regionWest),
    toMeters(regionSouth, regionEast),
  );
}
