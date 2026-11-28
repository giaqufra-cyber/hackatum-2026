import 'package:flutter/material.dart';

import '../data/geo.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/more_menu.dart';
import '../widgets/munich_basemap.dart';
import '../widgets/walk_map.dart';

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

  void _centreOnMe(RatschStore store) {
    store.resumeGps(); // end a demo walk: follow the real GPS again
    _map.jumpTo(store.userLocation, metersPerPixel: 0.9);
    if (!store.gpsLive) {
      final reason = store.gpsStatus ?? 'No GPS signal';
      showToast(context, 'No GPS position ($reason). Showing the demo position.');
    }
  }

  void _show(RatschTree t) =>
      _map.jumpTo(LatLon(t.lat, t.lon), metersPerPixel: 0.9);

  /// Only called for trees in reach (the map and preview enforce it).
  void _open(RatschTree t) {
    widget.onSelect(t.id);
    widget.onOpenTree(t.id);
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
          child: WalkMap(controller: _map, reveal: _reveal, onOpenTree: _open),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const MoreMenuButton(),
                  const SizedBox(height: 8),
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
                ],
              ),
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
              if (inReach && store.newWallCount(tree.id) > 0) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.forum_outlined,
                      size: 14,
                      color: RatschColors.forest,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${store.newWallCount(tree.id)} new '
                      '${store.newWallCount(tree.id) == 1 ? 'message' : 'messages'} '
                      'on ${tree.name}\'s wall',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: RatschColors.forest,
                      ),
                    ),
                  ],
                ),
              ],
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
                        'Demo: hold the map for a moment to walk there.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: RatschColors.warn,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
