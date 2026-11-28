import 'package:flutter/material.dart';

import '../data/mock_data.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/map_mock.dart';

/// "Explore Map": search + species filters, park map with tree pins and a
/// draggable "Trees near you" sheet.
class ExploreMapScreen extends StatefulWidget {
  const ExploreMapScreen({
    super.key,
    required this.rootedTreeIds,
    required this.onOpenTree,
  });

  final Set<String> rootedTreeIds;
  final ValueChanged<TreeInfo> onOpenTree;

  @override
  State<ExploreMapScreen> createState() => _ExploreMapScreenState();
}

class _ExploreMapScreenState extends State<ExploreMapScreen> {
  static const _filters = ['Nearby', 'Beech', 'Oak', 'Maple', 'Linden'];
  String _filter = 'Nearby';
  String _query = '';

  List<TreeInfo> get _trees {
    final q = _query.trim().toLowerCase();
    final list = nearbyTrees.where((t) {
      final matchesFilter = _filter == 'Nearby' || t.species == _filter;
      final matchesQuery = q.isEmpty ||
          t.title.toLowerCase().contains(q) ||
          t.species.toLowerCase().contains(q) ||
          t.latin.toLowerCase().contains(q) ||
          t.location.toLowerCase().contains(q);
      return matchesFilter && matchesQuery;
    }).toList()
      ..sort((a, b) => a.distanceM.compareTo(b.distanceM));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final trees = _trees;
    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              children: [
                _Header(onBell: () => _toast('No new notifications')),
                const SizedBox(height: 12),
                _SearchField(onChanged: (v) => setState(() => _query = v)),
                const SizedBox(height: 10),
                SizedBox(
                  height: 32,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _filters.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, i) => _FilterChip(
                      label: _filters[i],
                      icon: i == 0 ? Icons.near_me : null,
                      selected: _filters[i] == _filter,
                      onTap: () => setState(() => _filter = _filters[i]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: _ExploreMap(trees: trees, onOpenTree: widget.onOpenTree),
              ),
              DraggableScrollableSheet(
                initialChildSize: 0.5,
                minChildSize: 0.16,
                maxChildSize: 0.92,
                builder: (context, controller) => _NearbySheet(
                  controller: controller,
                  trees: trees,
                  rootedTreeIds: widget.rootedTreeIds,
                  onOpenTree: widget.onOpenTree,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBell});
  final VoidCallback onBell;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(
            color: WurzelColors.forest,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.park, size: 20, color: Colors.white),
        ),
        const SizedBox(width: 10),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Wurzel',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: WurzelColors.ink,
                height: 1.1,
              ),
            ),
            Text(
              'One tree. Many stories.',
              style: TextStyle(fontSize: 11, color: WurzelColors.muted),
            ),
          ],
        ),
        const Spacer(),
        CircleIconButton(
          icon: Icons.notifications_none,
          tooltip: 'Notifications',
          onTap: onBell,
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Search trees, parks, species…',
        hintStyle: const TextStyle(fontSize: 13, color: WurzelColors.muted),
        prefixIcon: const Icon(Icons.search, size: 20, color: WurzelColors.muted),
        suffixIcon: const Icon(Icons.tune, size: 18, color: WurzelColors.forest),
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: WurzelColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: WurzelColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: WurzelColors.forest, width: 1.4),
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? WurzelColors.forest : Colors.white,
      shape: StadiumBorder(
        side: BorderSide(color: selected ? WurzelColors.forest : WurzelColors.line),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: selected ? Colors.white : WurzelColors.forest),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : WurzelColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExploreMap extends StatelessWidget {
  const _ExploreMap({required this.trees, required this.onOpenTree});
  final List<TreeInfo> trees;
  final ValueChanged<TreeInfo> onOpenTree;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        // The sheet covers the lower half, so map content lives in the top half.
        final w = c.maxWidth;
        final h = c.maxHeight * 0.55;
        Offset at(Offset f) => Offset(f.dx * w, f.dy * h);
        final nearest = trees.isEmpty ? null : trees.first;

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            const Positioned.fill(child: CustomPaint(painter: MapMockPainter())),
            Positioned(
              left: w * 0.05,
              top: h * 0.24,
              child: const MapLabel('Englischer Garten', icon: Icons.place),
            ),
            Positioned(
              left: w * 0.76,
              top: h * 0.62,
              child: const MapLabel('Seehaus'),
            ),
            Positioned(
              top: 10,
              left: 0,
              right: 0,
              child: Center(
                child: InfoChip(
                  icon: Icons.gps_fixed,
                  label: 'GPS ±8m • ${nearbyTrees.length} trees in 300m',
                  background: WurzelColors.forestDark,
                  foreground: Colors.white,
                ),
              ),
            ),
            if (nearest != null) ...[
              // User position + accuracy ring near the nearest tree.
              Positioned(
                left: at(nearest.mapPos).dx - 46,
                top: at(nearest.mapPos).dy - 20,
                child: Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: WurzelColors.forest.withValues(alpha: 0.08),
                    border: Border.all(
                      color: WurzelColors.forest.withValues(alpha: 0.35),
                    ),
                  ),
                  alignment: const Alignment(0.35, 0.3),
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: WurzelColors.forestDark,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                  ),
                ),
              ),
            ],
            for (final t in trees)
              Positioned(
                left: at(t.mapPos).dx - 50,
                top: at(t.mapPos).dy - (t == nearest ? 40 : 14),
                width: 100,
                child: GestureDetector(
                  onTap: () => onOpenTree(t),
                  child: TreePin(
                    label: t == nearest ? '${t.name} • ${t.distanceM}m' : null,
                    muted: t != nearest,
                    size: t == nearest ? 30 : 24,
                  ),
                ),
              ),
            Positioned(
              right: 12,
              top: 10,
              child: CircleIconButton(
                icon: Icons.my_location,
                tooltip: 'Recenter',
                color: WurzelColors.forest,
                onTap: () {},
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NearbySheet extends StatelessWidget {
  const _NearbySheet({
    required this.controller,
    required this.trees,
    required this.rootedTreeIds,
    required this.onOpenTree,
  });

  final ScrollController controller;
  final List<TreeInfo> trees;
  final Set<String> rootedTreeIds;
  final ValueChanged<TreeInfo> onOpenTree;

  @override
  Widget build(BuildContext context) {
    final rest = trees.skip(1).toList();
    return Container(
      decoration: const BoxDecoration(
        color: WurzelColors.cream,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [
          BoxShadow(color: Color(0x1F000000), blurRadius: 14, offset: Offset(0, -2)),
        ],
      ),
      child: ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: WurzelColors.sandDark,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SectionHeader('Trees near you', action: 'See all »', onAction: () {}),
          const SizedBox(height: 10),
          if (trees.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No trees match. Try another filter.',
                  style: TextStyle(color: WurzelColors.muted),
                ),
              ),
            )
          else ...[
            _FeaturedTreeCard(
              tree: trees.first,
              rooted: rootedTreeIds.contains(trees.first.id),
              onTap: () => onOpenTree(trees.first),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < rest.length; i += 2) ...[
              Row(
                children: [
                  Expanded(
                    child: _SmallTreeCard(
                      tree: rest[i],
                      onTap: () => onOpenTree(rest[i]),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: i + 1 < rest.length
                        ? _SmallTreeCard(
                            tree: rest[i + 1],
                            onTap: () => onOpenTree(rest[i + 1]),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
          ],
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: WurzelColors.sand,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.gps_fixed, size: 16, color: WurzelColors.forest),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'GPS is accurate here. Walk closer — we unlock within 25m.',
                    style: TextStyle(fontSize: 11.5, color: WurzelColors.ink),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturedTreeCard extends StatelessWidget {
  const _FeaturedTreeCard({
    required this.tree,
    required this.rooted,
    required this.onTap,
  });

  final TreeInfo tree;
  final bool rooted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WurzelColors.forest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              PhotoPlaceholder(colors: tree.photo, width: 68, height: 76),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InfoChip(
                      icon: rooted ? Icons.lock_open : Icons.near_me,
                      label: '${tree.distanceM}m • ${rooted ? 'Unlocked' : 'Closest'}',
                      background: const Color(0xFFF2C76E),
                      foreground: WurzelColors.forestDark,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tree.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${tree.latin} • ~${tree.ageYears} yrs',
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                    const SizedBox(height: 6),
                    VisitorStack(count: tree.rootedCount, dark: true, size: 20),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallTreeCard extends StatelessWidget {
  const _SmallTreeCard({required this.tree, required this.onTap});
  final TreeInfo tree;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: WurzelColors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: WurzelColors.mint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.park_outlined,
                    size: 18, color: WurzelColors.forest),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${tree.distanceM}m away',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: WurzelColors.ink,
                      ),
                    ),
                    Text(
                      '${tree.name} • ${tree.storiesCount} stories',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: WurzelColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
