import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/munich_map.dart';

/// City dashboard (wow layer): Smile KPIs, gifts per district, reports by
/// type, activity heatmap and trees still without a partner shop.
class CityDashboardScreen extends StatelessWidget {
  const CityDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final byDistrict = store.giftsByDistrict().entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final reports = store.reportsByType().entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final weekGifts = store.giftsByDistrict().values.fold(0, (a, b) => a + b);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          const Text(
            'City dashboard',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
          const Text(
            'Smile KPIs for Munich · last 7 days (partly mock data)',
            style: TextStyle(fontSize: 12, color: RatschColors.muted),
          ),
          const SizedBox(height: 14),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.1,
            children: [
              _Kpi(
                'Gifts this week',
                _fmt(weekGifts),
                Icons.volunteer_activism,
              ),
              _Kpi(
                'Per tree / week',
                (weekGifts / store.trees.length).toStringAsFixed(2),
                Icons.park,
              ),
              _Kpi(
                'Hanging gifts redeemed',
                '${(store.redeemedShare * 100).round()}%',
                Icons.redeem,
              ),
              _Kpi('Notes left', _fmt(store.notesCount), Icons.edit_note),
              _Kpi(
                'Active communities',
                _fmt(store.activeCommunities),
                Icons.groups,
              ),
              _Kpi('Trees lit up', _fmt(store.litTrees), Icons.auto_awesome),
            ],
          ),
          const SizedBox(height: 18),
          const SectionHeader('Activity heatmap', icon: Icons.map_outlined),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: const SizedBox(height: 240, child: StaticCityMap()),
          ),
          const SizedBox(height: 18),
          const SectionHeader('Gifts per district', icon: Icons.bar_chart),
          const SizedBox(height: 8),
          _Bars(rows: [for (final e in byDistrict.take(10)) (e.key, e.value)]),
          const SizedBox(height: 18),
          const SectionHeader(
            'Neighbourhood reports',
            icon: Icons.flag_outlined,
          ),
          const SizedBox(height: 8),
          _Bars(rows: [for (final e in reports) (e.key.label, e.value)]),
          const SizedBox(height: 6),
          const Text(
            'Pitch: reports go straight to the responsible city department.',
            style: TextStyle(fontSize: 11, color: RatschColors.muted),
          ),
          const SizedBox(height: 18),
          const SectionHeader(
            'Looking for a partner shop',
            icon: Icons.storefront,
          ),
          const SizedBox(height: 8),
          Panel(
            child: Row(
              children: [
                Text(
                  _fmt(store.treesWithoutPartner),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'of ${_fmt(store.trees.length)} trees have no bakery, café or kiosk '
                    'within 300 m yet — our sales pipeline. ${store.shops.length} '
                    'partner shops in the Maxvorstadt pilot.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 200,
              child: StaticCityMap(filter: (RatschTree t) => t.hasPartner),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Highlighted: trees that already have a partner shop.',
            style: TextStyle(fontSize: 11, color: RatschColors.muted),
          ),
        ],
      ),
    );
  }

  static String _fmt(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi(this.label, this.value, this.icon);
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: RatschColors.muted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: RatschColors.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// Single-series horizontal bars: one hue, thin, rounded data end, value in ink.
class _Bars extends StatelessWidget {
  const _Bars({required this.rows});
  final List<(String, int)> rows;

  @override
  Widget build(BuildContext context) {
    final max = rows.fold(1, (m, r) => r.$2 > m ? r.$2 : m);
    return Panel(
      child: Column(
        children: [
          for (final (label, value) in rows)
            Tooltip(
              message: '$label: $value',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 130,
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, c) => Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            height: 10,
                            width: (c.maxWidth * value / max).clamp(
                              2.0,
                              c.maxWidth,
                            ),
                            decoration: const BoxDecoration(
                              color: RatschColors.leaf,
                              borderRadius: BorderRadius.horizontal(
                                right: Radius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 40,
                      child: Text(
                        '$value',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
