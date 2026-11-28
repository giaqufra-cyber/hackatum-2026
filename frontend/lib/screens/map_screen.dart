import 'package:flutter/material.dart';

import '../data/geo.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/more_menu.dart';
import '../widgets/munich_map.dart';
import '../widgets/munich_basemap.dart';
import '../widgets/walk_map.dart';

enum MapFilter {
  all('All', null),
  hanging('Hanging gifts', Icons.redeem),
  thirsty('Thirsty', Icons.water_drop_outlined),
  lit('Lit up', Icons.auto_awesome),
  noPartner('Needs a shop', Icons.storefront);

  const MapFilter(this.label, this.icon);
  final String label;
  final IconData? icon;
}

/// Screen 1 — Map overview: all Ratsch-Bäume in Munich, coloured by
/// decoration level, clustered when zoomed out.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.selectedId,
    required this.onSelect,
    required this.onOpenTree,
    this.playActivation = true,
  });

  final String? selectedId;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onOpenTree;

  /// Fill the map with trees on first open (demo step 2).
  final bool playActivation;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen>
    with SingleTickerProviderStateMixin {
  final _map = WalkMapController();
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
    value: widget.playActivation ? 0 : 1,
  );
  MapFilter _filter = MapFilter.all;
  bool _centred = false;
  bool _centredOnGps = false;

  @override
  void initState() {
    super.initState();
    if (widget.playActivation) _reveal.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_centred) {
      _centred = true;
      _map.jumpTo(RatschScope.read(context).userLocation);
    }
  }

  @override
  void dispose() {
    _map.dispose();
    _reveal.dispose();
    super.dispose();
  }

  TreeFilter? _treeFilter(RatschStore store) => switch (_filter) {
    MapFilter.all => null,
    MapFilter.hanging => (t) => store.hangingFor(t.id).isNotEmpty,
    MapFilter.thirsty => (t) => t.thirsty,
    MapFilter.lit => store.isLit,
    MapFilter.noPartner => (t) => !t.hasPartner,
  };

  void _centreOnMe(RatschStore store) =>
      _map.jumpTo(store.userLocation, metersPerPixel: 0.9);

  void _show(RatschTree t) =>
      _map.jumpTo(LatLon(t.lat, t.lon), metersPerPixel: 0.9);

  /// Only called for trees in reach (the map and preview enforce it).
  void _open(RatschTree t) {
    widget.onSelect(t.id);
    widget.onOpenTree(t.id);
  }

  void _replay(RatschStore store) {
    _centreOnMe(store);
    _reveal.forward(from: 0);
  }

  static RatschTree _nearest(RatschStore store) {
    // Backend trees arrive tile by tile; until then fall back to the mock ones.
    final candidates = store.mapTrees.isEmpty ? store.trees : store.mapTrees;
    var best = candidates.first;
    var bestD = double.infinity;
    for (final t in candidates) {
      final d = store.distanceToM(t);
      if (d < bestD) {
        bestD = d;
        best = t;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final nearest = _nearest(store);
    if (store.gpsLive && !_centredOnGps) {
      // First real GPS fix: jump to where the phone actually is.
      _centredOnGps = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? _map.jumpTo(store.userLocation) : null,
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: WalkMap(
            controller: _map,
            reveal: _reveal,
            filter: _treeFilter(store),
            onOpenTree: _open,
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(onInfo: () => _showAlgorithm(context, store)),
                const SizedBox(height: 8),
                AnimatedBuilder(
                  animation: _reveal,
                  builder: (context, _) => _CountBanner(
                    count: (store.mapTrees.length * _reveal.value).round(),
                    nearestM: store.distanceToM(nearest),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: MapFilter.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, i) {
                      final f = MapFilter.values[i];
                      return _FilterChip(
                        filter: f,
                        selected: f == _filter,
                        onTap: () => setState(() => _filter = f),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: Column(
                    children: [
                      CircleIconButton(
                        icon: Icons.my_location,
                        tooltip: 'Back to you',
                        color: RatschColors.forest,
                        onTap: () => _centreOnMe(store),
                      ),
                      const SizedBox(height: 8),
                      CircleIconButton(
                        icon: Icons.add,
                        tooltip: 'Zoom in',
                        color: RatschColors.forest,
                        onTap: () => _map.zoomBy(2),
                      ),
                      const SizedBox(height: 8),
                      CircleIconButton(
                        icon: Icons.remove,
                        tooltip: 'Zoom out',
                        color: RatschColors.forest,
                        onTap: () => _map.zoomBy(0.5),
                      ),
                      const SizedBox(height: 8),
                      CircleIconButton(
                        icon: Icons.zoom_out_map,
                        tooltip: 'Whole city',
                        color: RatschColors.forest,
                        onTap: _map.showWholeCity,
                      ),
                      const SizedBox(height: 8),
                      CircleIconButton(
                        icon: Icons.replay,
                        tooltip: 'Replay activation',
                        color: RatschColors.forest,
                        onTap: () => _replay(store),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerRight,
                child: MapAttribution(),
              ),
              const SizedBox(height: 4),
              const _Legend(),
              const SizedBox(height: 8),
              _TreePreview(
                tree: nearest,
                inReach: store.inReach(nearest),
                onOpen: () => _open(nearest),
                onShow: () => _show(nearest),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showAlgorithm(BuildContext context, RatschStore store) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: RatschColors.cream,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _AlgorithmSheet(
        steps: store.selectionFunnel,
        onReplay: () {
          Navigator.pop(ctx);
          _replay(store);
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onInfo});
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 10)],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: RatschColors.forest,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.park, size: 20, color: Colors.white),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ratsch-Baum',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                Text(
                  'Your neighbourhood tree. Make Munich smile.',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: RatschColors.muted),
                ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: onInfo,
            icon: const Icon(Icons.insights, size: 16),
            label: const Text('How we picked them'),
            style: TextButton.styleFrom(
              foregroundColor: RatschColors.forest,
              textStyle: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const MoreMenuButton(background: Colors.transparent),
        ],
      ),
    );
  }
}

class _CountBanner extends StatelessWidget {
  const _CountBanner({required this.count, required this.nearestM});
  final int count;
  final double nearestM;

  @override
  Widget build(BuildContext context) {
    final digits = count.toString();
    final pretty = digits.length > 3
        ? '${digits.substring(0, digits.length - 3)},${digits.substring(digits.length - 3)}'
        : digits;
    return Center(
      child: InfoChip(
        icon: Icons.park,
        label:
            '$pretty Ratsch-Bäume · yours is ${walkMinutes(nearestM)} min away',
        background: RatschColors.forestDark,
        foreground: Colors.white,
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.filter,
    required this.selected,
    required this.onTap,
  });
  final MapFilter filter;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? RatschColors.forest : Colors.white,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? RatschColors.forest : RatschColors.line,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (filter.icon != null) ...[
                Icon(
                  filter.icon,
                  size: 14,
                  color: selected ? Colors.white : RatschColors.forest,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                filter.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : RatschColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    const labels = ['Quiet', 'Growing', 'Active', 'Lit up'];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: RatschColors.activity[i],
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              labels[i],
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TreePreview extends StatelessWidget {
  const _TreePreview({
    required this.tree,
    required this.inReach,
    required this.onOpen,
    required this.onShow,
  });
  final RatschTree tree;

  /// Opening is only allowed when you stand at the tree.
  final bool inReach;
  final VoidCallback onOpen;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    final store = RatschScope.of(context);
    final hanging = store.hangingFor(tree.id).length;
    final level = store.activityLevel(tree);
    final dist = store.distanceToM(tree);
    return Material(
      color: Colors.white,
      elevation: 3,
      shadowColor: const Color(0x33000000),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: inReach ? onOpen : onShow,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: RatschColors.activity[level].withValues(
                        alpha: 0.18,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      level == 3 ? Icons.auto_awesome : Icons.park,
                      color: RatschColors.activity[level],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          inReach
                              ? "You're at this Ratsch-Baum"
                              : 'Your nearest Ratsch-Baum',
                          style: const TextStyle(
                            fontSize: 11,
                            color: RatschColors.muted,
                          ),
                        ),
                        Text(
                          tree.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${formatDistance(dist)} · ${walkMinutes(dist)} min walk · ${tree.id}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: RatschColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (inReach)
                    FilledButton(
                      onPressed: onOpen,
                      style: FilledButton.styleFrom(
                        backgroundColor: RatschColors.forest,
                        shape: const StadiumBorder(),
                      ),
                      child: const Text('Open'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: onShow,
                      icon: const Icon(Icons.near_me, size: 16),
                      label: const Text('Show'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: RatschColors.forest,
                        shape: const StadiumBorder(),
                        side: const BorderSide(color: RatschColors.line),
                      ),
                    ),
                ],
              ),
              if (!inReach) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.lock_outline,
                      size: 14,
                      color: RatschColors.warn,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Walk within ${RatschStore.reachM.round()} m to open it. '
                        'Demo: long-press the map to walk there.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: RatschColors.warn,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  InfoChip(
                    icon: Icons.auto_awesome,
                    label: '${store.ornaments(tree)} ornaments',
                    background: RatschColors.mint,
                    foreground: RatschColors.forest,
                  ),
                  if (hanging > 0)
                    InfoChip(
                      icon: Icons.redeem,
                      label: '$hanging hanging',
                      background: const Color(0xFFF8E1DA),
                      foreground: GiftTier.thing.color,
                    ),
                  if (tree.thirsty)
                    const InfoChip(
                      icon: Icons.water_drop_outlined,
                      label: 'Thirsty',
                      background: Color(0xFFDDEBF6),
                      foreground: Color(0xFF2F74C0),
                    ),
                  InfoChip(
                    icon: tree.hasPartner ? Icons.storefront : Icons.search,
                    label: partnerLabel(store, tree),
                    background: tree.hasPartner
                        ? RatschColors.mint
                        : const Color(0xFFFBEBD3),
                    foreground: tree.hasPartner
                        ? RatschColors.forest
                        : RatschColors.warn,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlgorithmSheet extends StatelessWidget {
  const _AlgorithmSheet({required this.steps, required this.onReplay});
  final List<SelectionStep> steps;
  final VoidCallback onReplay;

  @override
  Widget build(BuildContext context) {
    final max = steps.first.count.toDouble();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'How we picked the Ratsch-Bäume',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            const Text(
              'Automatically, from tree data. Every rule narrows the list until '
              "there's one tree about every 5 minutes' walk.",
              style: TextStyle(fontSize: 12.5, color: RatschColors.muted),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < steps.length; i++) ...[
              Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: RatschColors.forest,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      steps[i].label,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    _fmt(steps[i].count),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(30, 2, 0, 0),
                child: Text(
                  steps[i].detail,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: RatschColors.muted,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(30, 6, 0, 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: steps[i].count / max,
                    minHeight: 8,
                    backgroundColor: RatschColors.line,
                    color: i == steps.length - 1
                        ? RatschColors.amber
                        : RatschColors.leaf,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onReplay,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Watch the map fill up'),
                style: pillButton(),
              ),
            ),
          ],
        ),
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
